"""Check the OpenCode launcher injects instructions without leaking them."""
import importlib.util
import json
import os
from pathlib import Path
import stat
import subprocess
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[2] / 'system/apps/assistant/scripts/opencode_launch.py'
spec = importlib.util.spec_from_file_location('opencode_launch', SCRIPT)
launch = importlib.util.module_from_spec(spec)
spec.loader.exec_module(launch)

SECRET = 'Standing test instruction never to be printed.'


def fake_home(temp):
    """Return an env with a private state dir and a bin dir holding a fake opencode."""
    bin_dir = Path(temp) / 'bin'
    bin_dir.mkdir()
    fake = bin_dir / 'opencode'
    fake.write_text('#!/bin/sh\necho "var=${OPENCODE_CONFIG_CONTENT-unset}"\n')
    fake.chmod(0o755)
    return {'XDG_STATE_HOME': temp, 'PATH': str(bin_dir)}, bin_dir, fake


class OpenCodeLaunchTest(unittest.TestCase):
    def test_no_instructions_passthrough(self):
        with tempfile.TemporaryDirectory() as temp:
            env, _, _ = fake_home(temp)
            out, executable = launch.launch_environment('', ['opencode', 'acp'], dict(env))
            self.assertEqual(out, env)
            self.assertEqual(executable, 'opencode')
            self.assertFalse((Path(temp) / 'dweebo').exists())

    def test_instructions_file_and_environment(self):
        with tempfile.TemporaryDirectory() as temp:
            env, bin_dir, fake = fake_home(temp)
            out, executable = launch.launch_environment(SECRET, ['opencode', 'acp'], dict(env))
            folder = Path(temp) / 'dweebo'
            files = sorted(p.name for p in folder.iterdir() if p.name.startswith('opencode-instructions-'))
            self.assertEqual(len(files), 1)
            path = folder / files[0]
            self.assertEqual(path.read_text(), SECRET)
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
            self.assertEqual(stat.S_IMODE(folder.stat().st_mode), 0o700)
            config = json.loads(out['OPENCODE_CONFIG_CONTENT'])
            self.assertEqual(config, {'instructions': [str(path)]})
            self.assertEqual(executable, str(fake.resolve()))
            shim_dir = folder / 'shim'
            self.assertEqual(out['PATH'].split(os.pathsep)[0], str(shim_dir))
            self.assertEqual(out['PATH'].split(os.pathsep)[1], str(bin_dir))

    def test_identical_text_not_rewritten(self):
        with tempfile.TemporaryDirectory() as temp:
            env, _, _ = fake_home(temp)
            launch.launch_environment(SECRET, ['opencode', 'acp'], dict(env))
            path = next((Path(temp) / 'dweebo').glob('opencode-instructions-*.md'))
            os.utime(path, (1000000000, 1000000000))
            launch.launch_environment(SECRET, ['opencode', 'acp'], dict(env))
            self.assertEqual(path.stat().st_mtime, 1000000000)

    def test_merges_existing_config(self):
        with tempfile.TemporaryDirectory() as temp:
            env, _, _ = fake_home(temp)
            env['OPENCODE_CONFIG_CONTENT'] = json.dumps(
                {'model': 'opencode-go/glm-5.3', 'instructions': ['/other.md']})
            out, _ = launch.launch_environment(SECRET, ['opencode', 'acp'], dict(env))
            config = json.loads(out['OPENCODE_CONFIG_CONTENT'])
            self.assertEqual(config['model'], 'opencode-go/glm-5.3')
            self.assertEqual(len(config['instructions']), 2)
            self.assertEqual(config['instructions'][0], '/other.md')
            self.assertTrue(config['instructions'][1].endswith('.md'))

    def test_shim_strips_config_variable(self):
        with tempfile.TemporaryDirectory() as temp:
            env, _, _ = fake_home(temp)
            out, _ = launch.launch_environment(SECRET, ['opencode', 'acp'], dict(env))
            shim = Path(out['PATH'].split(os.pathsep)[0]) / 'opencode'
            self.assertIn('unset OPENCODE_CONFIG_CONTENT', shim.read_text())
            self.assertNotIn(SECRET, shim.read_text())
            probe = dict(out)
            probe['OPENCODE_CONFIG_CONTENT'] = '{"instructions":["leak.md"]}'
            result = subprocess.run([str(shim), 'acp'], env=probe, capture_output=True, text=True)
            self.assertEqual(result.stdout.strip(), 'var=unset')
            self.assertEqual(result.returncode, 0)

    def test_errors(self):
        with tempfile.TemporaryDirectory() as temp:
            env = {'XDG_STATE_HOME': temp, 'PATH': str(Path(temp) / 'nope')}
            with self.assertRaisesRegex(ValueError, 'Cannot find'):
                launch.launch_environment(SECRET, ['opencode', 'acp'], env)
        with tempfile.TemporaryDirectory() as temp:
            env, _, _ = fake_home(temp)
            env['OPENCODE_CONFIG_CONTENT'] = '{"instructions": "x"}'
            with self.assertRaisesRegex(ValueError, 'instructions must be a list'):
                launch.launch_environment(SECRET, ['opencode', 'acp'], env)


if __name__ == '__main__':
    unittest.main()
