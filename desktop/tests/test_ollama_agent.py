"""Check local-model routing and the shipped ACP bridge at the process boundary."""
import importlib.util
import json
import os
from pathlib import Path
import queue
import subprocess
import sys
import tempfile
import threading
import unittest
import urllib.error

SCRIPT = Path(__file__).resolve().parents[2] / 'system/apps/assistant/scripts/ollama_agent.py'
spec = importlib.util.spec_from_file_location('ollama_agent', SCRIPT)
agent = importlib.util.module_from_spec(spec)
spec.loader.exec_module(agent)


class FakeResponse:
    def __init__(self, text):
        self._text = text.encode('utf-8')

    def read(self):
        return self._text

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


class FakeOpener:
    def __init__(self, tags=None, context=None, fail=False):
        self.tags = tags or []
        self.context = context
        self.fail = fail
        self.calls = []

    def __call__(self, request, timeout=None):
        url = request.full_url if hasattr(request, 'full_url') else str(request)
        self.calls.append((url, timeout))
        if self.fail:
            raise urllib.error.URLError('connection refused')
        if url.endswith('/api/tags'):
            return FakeResponse(json.dumps({'models': [{'name': name} for name in self.tags]}))
        if url.endswith('/api/show'):
            return FakeResponse(json.dumps({'model_info': self.context or {}}))
        raise AssertionError('Unexpected request: ' + url)


class OllamaAgentTest(unittest.TestCase):
    def test_base_url_resolution(self):
        self.assertEqual(agent.base_url({}), agent.DEFAULT_BASE_URL)
        self.assertEqual(agent.base_url({'OLLAMA_BASE_URL': 'http://10.0.0.7:11434/v1'}), 'http://10.0.0.7:11434/v1')
        self.assertEqual(agent.base_url({'LLM_BASE_URL': 'http://10.0.0.8:8080/v1'}), 'http://10.0.0.8:8080/v1')
        self.assertEqual(agent.base_url({'OLLAMA_HOST': '127.0.0.1:11435'}), 'http://127.0.0.1:11435/v1')
        self.assertEqual(agent.base_url({'OLLAMA_HOST': 'http://10.0.0.9:11434'}), 'http://10.0.0.9:11434/v1')

    def test_model_selection_order(self):
        self.assertEqual(agent.choose_model('qwen2.5:7b', {}, opener=FakeOpener()), 'qwen2.5:7b')
        self.assertEqual(agent.choose_model(None, {'OLLAMA_MODEL': 'llama3.2'}, opener=FakeOpener()), 'llama3.2')
        self.assertEqual(agent.choose_model(None, {'LLM_MODEL': 'gemma2:9b'}, opener=FakeOpener()), 'gemma2:9b')
        opener = FakeOpener(tags=['llama3.2:latest', 'qwen2.5:7b'])
        self.assertEqual(agent.choose_model(None, {}, opener=opener), 'llama3.2:latest')

    def test_saved_default_model_file(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / 'dweebo/ollama-model'
            path.parent.mkdir(parents=True)
            path.write_text('qwen2.5-coder:7b\n')
            self.assertEqual(agent.choose_model(None, {'XDG_CONFIG_HOME': temp}, opener=FakeOpener()), 'qwen2.5-coder:7b')

    def test_no_models_errors_with_pull_hint(self):
        with self.assertRaisesRegex(ValueError, 'ollama pull'):
            agent.choose_model(None, {}, opener=FakeOpener(tags=[]))

    def test_unreachable_server_errors(self):
        with self.assertRaisesRegex(ValueError, 'ollama pull'):
            agent.choose_model(None, {}, opener=FakeOpener(fail=True))

    def test_launch_environment_sets_bridge_variables(self):
        opener = FakeOpener(tags=['llama3.2:latest'], context={'llama.context_length': 131072})
        env = agent.launch_environment(None, {}, opener=opener)
        self.assertEqual(env['LLM_BASE_URL'], agent.DEFAULT_BASE_URL)
        self.assertEqual(env['LLM_MODEL'], 'llama3.2:latest')
        self.assertEqual(env['LLM_API_KEY'], 'local-ai')
        self.assertTrue(env['LLM_SYSTEM_PROMPT'].startswith('You are Dweebo'))
        self.assertEqual(env['LLM_MODEL_CONTEXT'], '131072')
        self.assertTrue(any(url.endswith('/api/tags') for url, _ in opener.calls))
        self.assertTrue(any(url.endswith('/api/show') for url, _ in opener.calls))

    def test_context_window_failure_is_best_effort(self):
        opener = FakeOpener(tags=['llama3.2:latest'])
        self.assertNotIn('LLM_MODEL_CONTEXT', agent.launch_environment(None, {}, opener=opener))

    def test_launch_executes_bridge_with_scoped_environment(self):
        with tempfile.TemporaryDirectory() as temp:
            binary = Path(temp) / 'acp-bridge'
            binary.write_text('#!' + sys.executable + '\nimport json,os,sys\n'
                              'print(json.dumps({"args":sys.argv[1:],"base":os.environ.get("LLM_BASE_URL"),'
                              '"model":os.environ.get("LLM_MODEL"),"key":os.environ.get("LLM_API_KEY")}))\n')
            binary.chmod(0o755)
            env = dict(os.environ, PATH=temp + ':' + os.environ['PATH'])
            result = subprocess.run([sys.executable, str(SCRIPT), 'qwen2.5:7b'], env=env,
                                    capture_output=True, timeout=10)
            self.assertEqual(result.returncode, 0, result.stderr)
            actual = json.loads(result.stdout)
            self.assertEqual(actual['args'], [])
            self.assertEqual(actual['base'], agent.DEFAULT_BASE_URL)
            self.assertEqual(actual['model'], 'qwen2.5:7b')
            self.assertEqual(actual['key'], 'local-ai')

    def test_usage_error_exit_code(self):
        invalid = subprocess.run([sys.executable, str(SCRIPT), '--bogus'], capture_output=True)
        self.assertEqual(invalid.returncode, 2)

    def test_shipped_bridge_speaks_acp(self):
        binary = SCRIPT.parent / 'acp-bridge'
        if not binary.is_file():
            self.skipTest('acp-bridge binary is not shipped')
        env = dict(os.environ, LLM_BASE_URL='http://127.0.0.1:9/v1', LLM_MODEL='test-model')
        proc = subprocess.Popen([str(binary)], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                stderr=subprocess.DEVNULL, text=True, env=env)
        lines = queue.Queue()
        threading.Thread(target=lambda: [lines.put(line) for line in proc.stdout], daemon=True).start()
        try:
            proc.stdin.write(json.dumps({'jsonrpc': '2.0', 'id': 1, 'method': 'initialize',
                                         'params': {'protocolVersion': 1, 'clientCapabilities': {}}}) + '\n')
            proc.stdin.flush()
            try:
                line = lines.get(timeout=10)
            except queue.Empty:
                self.fail('acp-bridge did not answer initialize')
            reply = json.loads(line)
            self.assertEqual(reply.get('id'), 1)
            result = reply.get('result', {})
            self.assertEqual(result.get('protocolVersion'), 1)
            self.assertIn('agentCapabilities', result)
        finally:
            proc.stdin.close()
            proc.wait(timeout=5)


if __name__ == '__main__':
    unittest.main()
