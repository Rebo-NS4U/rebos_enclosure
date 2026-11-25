#!/usr/bin/env python3
"""Launch local Ollama models inside Dweebo through the acp-bridge ACP agent.

Ollama only speaks Chat Completions, which the Codex ACP adapter no longer
accepts for custom providers, so this launcher runs acp-bridge instead: a
self-contained ACP agent that drives Ollama or any OpenAI-compatible local
endpoint. No API key or model weights ever leave the machine.
"""
import json
import os
from pathlib import Path
import shutil
import sys
import urllib.error
import urllib.request

BRIDGE = 'acp-bridge'
DEFAULT_BASE_URL = 'http://127.0.0.1:11434/v1'
BASE_URL_NAMES = ('OLLAMA_BASE_URL', 'LLM_BASE_URL')
MODEL_NAMES = ('OLLAMA_MODEL', 'LLM_MODEL')
DEFAULT_CONTEXT = 32768


def base_url(environment=None):
    env = os.environ if environment is None else environment
    for name in BASE_URL_NAMES:
        value = env.get(name, '').strip()
        if value:
            return value
    host = env.get('OLLAMA_HOST', '').strip()
    if host:
        if not host.startswith(('http://', 'https://')):
            host = 'http://' + host
        return host.rstrip('/') + '/v1'
    return DEFAULT_BASE_URL


def fetch_tags(base, opener=None, timeout=5):
    """Installed model names from the Ollama-native endpoint (best effort)."""
    root = base.rsplit('/v1', 1)[0].rstrip('/')
    request = opener if opener is not None else urllib.request.urlopen
    with request(root + '/api/tags', timeout=timeout) as response:
        payload = json.loads(response.read().decode('utf-8'))
    models = payload.get('models', []) if isinstance(payload, dict) else []
    names = [str(model.get('name') or '').strip() for model in models if isinstance(model, dict)]
    return [name for name in names if name]


def fetch_context_length(model, base, opener=None, timeout=5):
    """Context window from Ollama's native model info (best effort)."""
    root = base.rsplit('/v1', 1)[0].rstrip('/')
    body = json.dumps({'name': model}).encode('utf-8')
    request = urllib.request.Request(root + '/api/show', data=body,
                                     headers={'Content-Type': 'application/json'})
    open_request = opener if opener is not None else urllib.request.urlopen
    with open_request(request, timeout=timeout) as response:
        payload = json.loads(response.read().decode('utf-8'))
    info = payload.get('model_info', {}) if isinstance(payload, dict) else {}
    for key in ('llama.context_length', 'qwen2.context_length', 'context_length'):
        value = info.get(key)
        if isinstance(value, int) and value > 0:
            return value
    return None


def choose_model(selection=None, environment=None, opener=None):
    if selection:
        return selection
    env = os.environ if environment is None else environment
    for name in MODEL_NAMES:
        value = env.get(name, '').strip()
        if value:
            return value
    config = Path(env.get('XDG_CONFIG_HOME', str(Path.home() / '.config')))
    saved = config / 'dweebo/ollama-model'
    if saved.is_file():
        value = saved.read_text().strip()
        if value:
            return value
    base = base_url(env)
    try:
        tags = fetch_tags(base, opener=opener)
    except (OSError, ValueError, urllib.error.URLError):
        tags = []
    if not tags:
        raise ValueError('Ollama has no models installed. Run `ollama pull llama3.2` first, then choose this backend again.')
    return tags[0]


def launch_environment(selection=None, environment=None, opener=None):
    env = dict(os.environ if environment is None else environment)
    base = base_url(env)
    model = choose_model(selection, env, opener=opener)
    env['LLM_BASE_URL'] = base
    env['LLM_MODEL'] = model
    env['LLM_API_KEY'] = env.get('LLM_API_KEY', '').strip() or 'local-ai'
    env['LLM_SYSTEM_PROMPT'] = env.get('LLM_SYSTEM_PROMPT', '').strip() or 'You are Dweebo, a helpful assistant. Answer the user directly and concisely. Use tools only for concrete tasks.'
    try:
        context = fetch_context_length(model, base, opener=opener)
    except (OSError, ValueError, urllib.error.URLError):
        context = None
    if context:
        env['LLM_MODEL_CONTEXT'] = str(context)
    return env


def main():
    try:
        if sys.argv[1:] == ['--models']:
            base = base_url()
            try:
                tags = fetch_tags(base)
            except (OSError, ValueError, urllib.error.URLError) as error:
                print('Dweebo Ollama: cannot reach ' + base + ': ' + str(error), file=sys.stderr)
                return 1
            print(json.dumps(tags))
            return 0
        if len(sys.argv) > 2 or any(arg.startswith('-') for arg in sys.argv[1:]):
            print('Usage: ollama_agent.py [--models] [model]', file=sys.stderr)
            return 2
        env = launch_environment(sys.argv[1] if sys.argv[1:] else None)
    except (ValueError, OSError) as error:
        print('Dweebo Ollama: ' + str(error), file=sys.stderr)
        return 1
    binary = shutil.which(BRIDGE, path=env.get('PATH')) or str(Path(__file__).with_name(BRIDGE))
    os.execvpe(binary, [binary], env)


if __name__ == '__main__':
    raise SystemExit(main())
