"""Check Requesty routing is opt-in per backend and keeps the key out of config."""
import importlib.util
import json
import os
from pathlib import Path
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[2] / 'system/apps/assistant/scripts/requesty_launch.py'
spec = importlib.util.spec_from_file_location('requesty_launch', SCRIPT)
launch = importlib.util.module_from_spec(spec)
spec.loader.exec_module(launch)


def home(temp, settings=None, key=None, mode=0o600):
    folder = Path(temp) / 'dweebo'
    folder.mkdir()
    if settings is not None:
        (folder / 'requesty.json').write_text(json.dumps(settings))
    if key:
        path = folder / 'requesty-api-key'
        path.write_text(key)
        path.chmod(mode)
    return {'XDG_CONFIG_HOME': temp}


class RequestyTest(unittest.TestCase):
    def test_disabled_backend_is_unchanged(self):
        with tempfile.TemporaryDirectory() as temp:
            env = home(temp, {'codex': True})
            env['REQUESTY_API_KEY'] = 'test-only'
            self.assertEqual(launch.launch_environment('claude', env), env)
        with tempfile.TemporaryDirectory() as temp:
            env = {'XDG_CONFIG_HOME': temp}
            self.assertEqual(launch.launch_environment('codex', env), env)

    def test_codex_uses_policy_and_keeps_config(self):
        with tempfile.TemporaryDirectory() as temp:
            env = home(temp, {'codex': True, 'model': 'policy/mine'}, 'test-only')
            env['CODEX_CONFIG'] = json.dumps({'approval_policy': 'on-request', 'model_providers': {'o': {}}})
            out = launch.launch_environment('codex', env)
            config = json.loads(out['CODEX_CONFIG'])
            self.assertEqual(config['model'], 'policy/mine')
            self.assertEqual(config['approval_policy'], 'on-request')
            self.assertIn('o', config['model_providers'])
            provider = config['model_providers']['dweebo_requesty']
            self.assertEqual(provider['base_url'], 'https://router.requesty.ai/v1')
            self.assertNotIn('test-only', out['CODEX_CONFIG'])
            self.assertEqual(out['REQUESTY_API_KEY'], 'test-only')

    def test_claude_environment(self):
        with tempfile.TemporaryDirectory() as temp:
            env = home(temp, {'claude': True}, 'test-only')
            env['ANTHROPIC_API_KEY'] = 'other'
            out = launch.launch_environment('claude', env)
            self.assertEqual(out['ANTHROPIC_BASE_URL'], 'https://router.requesty.ai')
            self.assertEqual(out['ANTHROPIC_AUTH_TOKEN'], 'test-only')
            self.assertEqual(out['ANTHROPIC_MODEL'], 'policy/auto')
            self.assertNotIn('ANTHROPIC_API_KEY', out)

    def test_key_errors(self):
        with tempfile.TemporaryDirectory() as temp:
            with self.assertRaisesRegex(ValueError, 'Create'):
                launch.launch_environment('claude', home(temp, {'claude': True}))
        with tempfile.TemporaryDirectory() as temp:
            with self.assertRaisesRegex(ValueError, '600'):
                launch.launch_environment('claude', home(temp, {'claude': True}, 'k', 0o644))


if __name__ == '__main__':
    unittest.main()
