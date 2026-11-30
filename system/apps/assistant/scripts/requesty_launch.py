#!/usr/bin/env python3
"""Optionally route a Dweebo backend through Requesty, then exec its command.

Usage: requesty_launch.py <codex|claude> -- <command> [args...]

Settings live in ~/.config/dweebo/requesty.json (private, never shipped):
  {"codex": true, "claude": false, "model": "policy/auto"}
"model" is a Requesty Auto routing policy ("policy/<name>") or any model ID.
The key is read from REQUESTY_API_KEY or ~/.config/dweebo/requesty-api-key
(permissions 600). With a backend disabled the command runs unchanged.
"""
import json
import os
from pathlib import Path
import sys

OPENAI_URL = "https://router.requesty.ai/v1"
ANTHROPIC_URL = "https://router.requesty.ai"
DEFAULT_MODEL = "policy/auto"


def _config_dir(env):
    return Path(env.get("XDG_CONFIG_HOME", str(Path.home() / ".config"))) / "dweebo"


def read_settings(env):
    path = _config_dir(env) / "requesty.json"
    if not path.is_file():
        return {}
    try:
        data = json.loads(path.read_text())
    except (OSError, ValueError) as error:
        raise ValueError("Cannot read " + str(path) + ": " + str(error))
    if not isinstance(data, dict):
        raise ValueError(str(path) + " must hold a JSON object")
    return data


def read_key(env):
    key = env.get("REQUESTY_API_KEY", "").strip()
    if key:
        return key
    path = _config_dir(env) / "requesty-api-key"
    if path.is_file():
        if path.stat().st_mode & 0o077:
            raise ValueError("Set permissions to 600 on " + str(path))
        key = path.read_text().strip()
    if not key:
        raise ValueError("Create ~/.config/dweebo/requesty-api-key with your Requesty key (permissions 600).")
    return key


def launch_environment(backend, environment=None):
    """Return the environment for backend, routed through Requesty if enabled."""
    env = dict(os.environ if environment is None else environment)
    settings = read_settings(env)
    if backend not in ("codex", "claude") or settings.get(backend) is not True:
        return env
    key = read_key(env)
    model = str(settings.get("model") or DEFAULT_MODEL)
    if backend == "codex":
        config = json.loads(env.get("CODEX_CONFIG", "{}"))
        if not isinstance(config, dict):
            raise ValueError("CODEX_CONFIG must be a JSON object")
        config.update({"model": model, "model_provider": "dweebo_requesty"})
        config.setdefault("model_providers", {})["dweebo_requesty"] = {
            "name": "Requesty", "base_url": OPENAI_URL,
            "env_key": "REQUESTY_API_KEY", "wire_api": "responses",
            "requires_openai_auth": False,
        }
        env["CODEX_CONFIG"] = json.dumps(config)
        env["MODEL_PROVIDER"] = "dweebo_requesty"
        env["REQUESTY_API_KEY"] = key
    else:
        env.update({
            "ANTHROPIC_BASE_URL": ANTHROPIC_URL,
            "ANTHROPIC_AUTH_TOKEN": key,
            "ANTHROPIC_MODEL": model,
            "ANTHROPIC_DEFAULT_OPUS_MODEL": model,
            "ANTHROPIC_DEFAULT_SONNET_MODEL": model,
            "ANTHROPIC_DEFAULT_HAIKU_MODEL": model,
        })
        env.pop("ANTHROPIC_API_KEY", None)
    return env


def main(argv):
    if len(argv) < 4 or argv[2] != "--":
        print("Usage: requesty_launch.py <codex|claude> -- <command...>", file=sys.stderr)
        return 2
    try:
        env = launch_environment(argv[1])
    except (ValueError, OSError) as error:
        print("Dweebo Requesty: " + str(error), file=sys.stderr)
        return 1
    command = argv[3:]
    os.execvpe(command[0], command, env)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
