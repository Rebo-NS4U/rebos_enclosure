"""Check private credentials and provider routing at the process boundary."""
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[2] / 'system/apps/assistant/scripts/deepseek_agent.py'
spec = importlib.util.spec_from_file_location('deepseek_agent', SCRIPT)
agent = importlib.util.module_from_spec(spec)
spec.loader.exec_module(agent)


class DeepSeekAgentTest(unittest.TestCase):
    def test_provider_overrides_preserve_permissions_and_shared_config(self):
        original = {'approval_policy': 'on-request', 'sandbox_workspace_write': {'network_access': False},
                    'features': {'shell_tool': True}, 'model_providers': {'other': {'name': 'Other'}}}
        for selection in agent.MODELS:
            env = agent.launch_environment(selection, {'DEEPSEEK_API_KEY': 'sk-test-only', 'CODEX_CONFIG': json.dumps(original)})
            config = json.loads(env['CODEX_CONFIG'])
            self.assertEqual(config['approval_policy'], original['approval_policy'])
            self.assertEqual(config['sandbox_workspace_write'], original['sandbox_workspace_write'])
            self.assertTrue(config['features']['shell_tool'])
            self.assertEqual(config['model_providers']['other'], original['model_providers']['other'])
            self.assertEqual(config['model'], agent.MODELS[selection])
            provider = config['model_providers'][config['model_provider']]
            self.assertEqual(provider['wire_api'], 'responses')
            self.assertEqual(provider['base_url'], agent.BASE_URL)
            self.assertEqual(provider['env_key'], 'DEEPSEEK_API_KEY')
            self.assertFalse(provider['requires_openai_auth'])
            self.assertNotIn('sk-test-only', env['CODEX_CONFIG'])

    def test_private_file_and_missing_key(self):
        with tempfile.TemporaryDirectory() as temp:
            env = {'XDG_CONFIG_HOME': temp}
            with self.assertRaisesRegex(ValueError, 'Create'):
                agent.launch_environment('flash', env)
            path = Path(temp) / 'dweebo/deepseek-api-key'
            path.parent.mkdir()
            path.write_text('sk-test-only\n')
            path.chmod(0o644)
            with self.assertRaisesRegex(ValueError, '600'):
                agent.launch_environment('flash', env)
            path.chmod(0o600)
            self.assertEqual(agent.launch_environment('flash', env)['DEEPSEEK_API_KEY'], 'sk-test-only')
            path.write_text('not-a-deepseek-key\n')
            with self.assertRaisesRegex(ValueError, 'sk-'):
                agent.launch_environment('flash', env)

    def test_save_key_prompt_and_permissions(self):
        with tempfile.TemporaryDirectory() as temporary:
            env = {'XDG_CONFIG_HOME': temporary, 'DEEPSEEK_API_KEY': 'sk-test-import'}
            path = agent.save_key(env, prompt=lambda _: self.fail('exported key should not prompt'))
            self.assertEqual(path.read_text(), 'sk-test-import\n')
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)
            target = Path(temporary) / 'private-key-target'
            target.write_text('old')
            path.unlink()
            path.symlink_to(target)
            agent.save_key({'XDG_CONFIG_HOME': temporary}, prompt=lambda _: 'sk-test-replacement')
            self.assertTrue(path.is_symlink())
            self.assertEqual(target.read_text(), 'sk-test-replacement\n')
            with self.assertRaises(ValueError):
                agent.save_key({'XDG_CONFIG_HOME': temporary}, prompt=lambda _: '')
            self.assertEqual(target.read_text(), 'sk-test-replacement\n')
            with self.assertRaises(ValueError):
                agent.save_key({'XDG_CONFIG_HOME': temporary}, prompt=lambda _: 'not-sk')
            self.assertEqual(target.read_text(), 'sk-test-replacement\n')

    def test_catalog_contains_both_models_without_openai_defaults(self):
        env = agent.launch_environment('flash', {'DEEPSEEK_API_KEY': 'sk-test-only'})
        config = json.loads(env['CODEX_CONFIG'])
        catalog = json.loads(Path(config['model_catalog_json']).read_text())
        self.assertEqual({model['slug'] for model in catalog['models']}, set(agent.MODELS.values()))
        flash = next(model for model in catalog['models'] if model['slug'] == 'deepseek-flash')
        self.assertEqual(flash['input_modalities'], ['text', 'image'])
        for model in catalog['models']:
            self.assertFalse(model['use_responses_lite'])
            self.assertGreater(model['context_window'], 0)
            self.assertIn('Respond to greetings naturally', model['model_messages']['instructions_template'])
            self.assertEqual({level['effort'] for level in model['supported_reasoning_levels']},
                             {'low', 'high', 'max'})
            # Codex parses the catalog strictly; every required field must be present.
            self.assertEqual(model['experimental_supported_tools'], [])
            for required in ('include_plugin_usage_instructions', 'include_apps_usage_instructions',
                             'additional_speed_tiers', 'service_tiers', 'supports_search_tool',
                             'supports_experimental_context', 'supports_reasoning_effort_updates',
                             'node_repl_auto_review_required', 'node_repl_disabled',
                             'multi_agent_reasoning_effort'):
                self.assertIn(required, model)

    def test_invalid_configuration(self):
        for config in ('[]', 'null', '{'):
            with self.assertRaises(ValueError):
                agent.launch_environment('flash', {'DEEPSEEK_API_KEY': 'sk-test-only', 'CODEX_CONFIG': config})

    def test_launch_executes_acp_with_scoped_environment(self):
        with tempfile.TemporaryDirectory() as temp:
            binary = Path(temp) / 'npx'
            binary.write_text('#!' + sys.executable + '\nimport json,os,sys\nprint(json.dumps({"args":sys.argv[1:],"provider":os.environ["MODEL_PROVIDER"],"config":json.loads(os.environ["CODEX_CONFIG"])}))\n')
            binary.chmod(0o755)
            env = dict(os.environ, PATH=temp + ':' + os.environ['PATH'], DEEPSEEK_API_KEY='sk-test-only', CODEX_CONFIG='{}')
            result = subprocess.run([sys.executable, str(SCRIPT), 'flash'], env=env, capture_output=True, timeout=10)
            self.assertEqual(result.returncode, 0, result.stderr)
            actual = json.loads(result.stdout)
            self.assertEqual(actual['args'], ['-y', '@agentclientprotocol/codex-acp'])
            self.assertEqual(actual['provider'], 'dweebo_deepseek')
            self.assertEqual(actual['config']['model'], agent.MODELS['flash'])
            invalid = subprocess.run([sys.executable, str(SCRIPT), 'unknown'], env=env, capture_output=True)
            self.assertEqual(invalid.returncode, 2)


if __name__ == '__main__':
    unittest.main()
