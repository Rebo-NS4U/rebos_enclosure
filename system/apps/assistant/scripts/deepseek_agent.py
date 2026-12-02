#!/usr/bin/env python3
"""Launch a DeepSeek model inside Dweebo's Codex ACP backend.

DeepSeek's API speaks the OpenAI Responses protocol natively, so the stock
Codex ACP adapter drives it like any first-party provider: the launcher only
selects the model, mounts the private API key from the environment and points
the adapter at DeepSeek's public endpoint.
"""
import getpass
import json
import os
from pathlib import Path
import shutil
import sys

MODELS = {
    "flash": "deepseek-flash",
    "pro": "deepseek-v4-pro",
}

PROVIDER = "dweebo_deepseek"
BASE_URL = "https://api.deepseek.com/"
KEY_NAMES = ('DEEPSEEK_API_KEY',)


def launch_environment(selection="flash", environment=None):
    env = dict(os.environ if environment is None else environment)
    key = env.get("DEEPSEEK_API_KEY", "").strip()
    if not key:
        config = Path(env.get("XDG_CONFIG_HOME", str(Path.home() / ".config")))
        path = config / "dweebo/deepseek-api-key"
        if path.is_file():
            if path.stat().st_mode & 0o077:
                raise ValueError("Set permissions to 600 on " + str(path))
            key = path.read_text().strip()
    if not key:
        raise ValueError("Create ~/.config/dweebo/deepseek-api-key with your DeepSeek key (permissions 600).")
    if not key.startswith("sk-"):
        raise ValueError("The DeepSeek API key must start with sk-.")
    model = MODELS.get(selection)
    if not model:
        raise ValueError("Choose flash or pro")
    env["DEEPSEEK_API_KEY"] = key
    config = json.loads(env.get("CODEX_CONFIG", "{}"))
    if not isinstance(config, dict):
        raise ValueError("CODEX_CONFIG must be a JSON object")
    config.setdefault("sandbox_workspace_write", {}).setdefault("network_access", True)
    config.update({
        "model": model,
        "model_provider": PROVIDER,
        "model_catalog_json": str(Path(__file__).with_name("deepseek_models.json")),
        "features": {**config.get("features", {}), "memories": False},
        "memories": {**config.get("memories", {}), "generate_memories": False, "use_memories": False},
    })
    providers = config.setdefault("model_providers", {})
    providers[PROVIDER] = {
        "name": "DeepSeek",
        "base_url": BASE_URL,
        "env_key": "DEEPSEEK_API_KEY",
        "wire_api": "responses",
        "requires_openai_auth": False,
    }
    env["CODEX_CONFIG"] = json.dumps(config)
    env["MODEL_PROVIDER"] = PROVIDER
    env["INITIAL_AGENT_MODE"] = "workspace-write"
    env["REBOS_CODEX_BINARY"] = shutil.which("codex", path=env.get("PATH")) or "codex"
    env["CODEX_PATH"] = str(Path(__file__).with_name("codex_workspace.py"))
    return env


def save_key(environment=None, prompt=getpass.getpass):
    env = os.environ if environment is None else environment
    key = next((env[name].strip() for name in KEY_NAMES if env.get(name, '').strip()), '')
    if not key:
        key = prompt('DeepSeek API key (hidden): ').strip()
    if not key:
        raise ValueError('No key provided; the saved key was not changed.')
    if not key.startswith('sk-'):
        raise ValueError('The DeepSeek API key must start with sk-; the saved key was not changed.')
    config = Path(env.get('XDG_CONFIG_HOME', str(Path.home() / '.config')))
    path = (config / 'dweebo/deepseek-api-key').resolve()
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    descriptor = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(descriptor, 'w') as output:
        os.fchmod(output.fileno(), 0o600)
        output.write(key + '\n')
    return path


def main():
    try:
        if sys.argv[1:] == ['--save-key']:
            save_key()
            print('DeepSeek key saved privately. Choose Backend → DeepSeek in Dweebo.')
            return 0
        if len(sys.argv) > 2 or (sys.argv[1:] and sys.argv[1] not in MODELS):
            print('Usage: deepseek_agent.py [flash|pro] [--save-key]', file=sys.stderr)
            return 2
        env = launch_environment(sys.argv[1] if sys.argv[1:] else 'flash')
    except (ValueError, OSError) as error:
        print('Dweebo DeepSeek: ' + str(error), file=sys.stderr)
        return 1
    os.execvpe("npx", ["npx", "-y", "@agentclientprotocol/codex-acp"], env)


if __name__ == "__main__":
    raise SystemExit(main())
