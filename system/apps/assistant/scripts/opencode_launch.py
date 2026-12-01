#!/usr/bin/env python3
"""Inject standing instructions into an OpenCode ACP launch, then exec it.

Usage: opencode_launch.py [--instructions TEXT] -- opencode acp

OpenCode's ACP server takes no system-prompt append, but it honours the
top-level "instructions" config key (a list of file paths). With
--instructions TEXT the launcher:
  1. stores TEXT in a private file under the Dweebo state directory
     (${XDG_STATE_HOME:-~/.local/state}/dweebo/opencode-instructions-<sha1>.md,
     permissions 600, directory permissions 700; the file is left alone when
     the stored text is already identical);
  2. merges {"instructions":[file]} into any existing OPENCODE_CONFIG_CONTENT
     JSON, appending to an existing instructions list and keeping other keys;
  3. writes a shim directory with an `opencode` script that drops
     OPENCODE_CONFIG_CONTENT and execs the real opencode, and prepends that
     directory to PATH so planner-spawned `opencode run` subprocesses do not
     inherit the planner instructions;
  4. execs the resolved opencode with the merged environment.
Without --instructions (or with empty text) the command runs unchanged.
The instruction text is never printed.
"""
import hashlib
import json
import os
from pathlib import Path
import shlex
import shutil
import sys

USAGE = "Usage: opencode_launch.py [--instructions TEXT] -- <command...>"


def state_dir(env):
    base = env.get("XDG_STATE_HOME") or str(Path.home() / ".local/state")
    return Path(base) / "dweebo"


def instructions_path(text, env):
    digest = hashlib.sha1(text.encode("utf-8")).hexdigest()[:12]
    return state_dir(env) / ("opencode-instructions-" + digest + ".md")


def store_instructions(text, env):
    """Write text to its private file (mode 600) and return the path."""
    path = instructions_path(text, env)
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    path.parent.chmod(0o700)
    try:
        same = path.is_file() and path.read_text() == text
    except OSError:
        same = False
    if not same:
        path.write_text(text)
        path.chmod(0o600)
    return path


def merged_config(file, env):
    """Return OPENCODE_CONFIG_CONTENT with file appended to its instructions."""
    raw = env.get("OPENCODE_CONFIG_CONTENT", "").strip()
    config = {}
    if raw:
        try:
            config = json.loads(raw)
        except ValueError as error:
            raise ValueError("OPENCODE_CONFIG_CONTENT is not valid JSON") from error
        if not isinstance(config, dict):
            raise ValueError("OPENCODE_CONFIG_CONTENT must be a JSON object")
    instructions = config.get("instructions")
    if instructions is None:
        instructions = []
    elif not isinstance(instructions, list):
        raise ValueError("OPENCODE_CONFIG_CONTENT instructions must be a list")
    if str(file) not in instructions:
        instructions = list(instructions) + [str(file)]
    merged = dict(config)
    merged["instructions"] = instructions
    return merged


def resolve_command(command, env):
    path = shutil.which(command[0], path=env.get("PATH") or os.defpath)
    if path is None:
        raise ValueError("Cannot find the opencode executable on PATH")
    return str(Path(path).resolve())


def write_shim(real_path, env):
    """Write the PATH shim that strips OPENCODE_CONFIG_CONTENT; return its dir."""
    folder = state_dir(env) / "shim"
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    folder.chmod(0o700)
    shim = folder / "opencode"
    script = "#!/bin/sh\nunset OPENCODE_CONFIG_CONTENT\nexec %s \"$@\"\n" % shlex.quote(real_path)
    try:
        same = shim.is_file() and shim.read_text() == script
    except OSError:
        same = False
    if not same:
        shim.write_text(script)
        shim.chmod(0o755)
    return folder


def launch_environment(instructions, command, environment=None):
    """Return (environment, executable) for command with instructions injected.

    Without instructions the environment is returned unchanged and the command
    is executed as given.
    """
    env = dict(os.environ if environment is None else environment)
    if not instructions:
        return env, command[0]
    file = store_instructions(instructions, env)
    env["OPENCODE_CONFIG_CONTENT"] = json.dumps(merged_config(file, env))
    real_path = resolve_command(command, env)
    folder = write_shim(real_path, env)
    env["PATH"] = str(folder) + os.pathsep + env.get("PATH", os.defpath)
    return env, real_path


def main(argv):
    instructions = ""
    rest = list(argv[1:])
    while rest and rest[0] != "--":
        if rest[0] == "--instructions" and len(rest) >= 2:
            instructions = rest[1]
            rest = rest[2:]
        else:
            print(USAGE, file=sys.stderr)
            return 2
    if len(rest) < 2 or rest[0] != "--":
        print(USAGE, file=sys.stderr)
        return 2
    command = rest[1:]
    try:
        env, executable = launch_environment(instructions, command)
    except (ValueError, OSError) as error:
        print("Dweebo OpenCode: " + str(error), file=sys.stderr)
        return 1
    os.execvpe(executable, command, env)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
