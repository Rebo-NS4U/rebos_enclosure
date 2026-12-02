import fcntl
import hashlib
import json
import os
from pathlib import Path
import socket
import sys


def request(message):
    with socket.socket(socket.AF_UNIX) as connection:
        connection.settimeout(2)
        connection.connect(os.environ["NIRI_SOCKET"])
        connection.sendall(json.dumps(message).encode() + b"\n")
        with connection.makefile("rb") as response:
            reply = json.loads(response.readline())
    if "Ok" not in reply:
        raise RuntimeError(str(reply))
    return reply["Ok"]


def focus(workspace):
    request({"Action": {"FocusWorkspace": {"reference": {"Id": workspace}}}})


def toggle_desktop(clicked_output):
    session = hashlib.sha256(os.environ["NIRI_SOCKET"].encode()).hexdigest()[:16]
    state_path = Path(os.environ["XDG_RUNTIME_DIR"]) / f"orbit-desktop-{session}.json"
    with state_path.open("a+", encoding="utf-8") as state:
        fcntl.flock(state, fcntl.LOCK_EX)
        state.seek(0)
        saved = json.loads(state.read() or "{}")

        workspaces = request("Workspaces")["Workspaces"]
        occupied = {window["workspace_id"] for window in request("Windows")["Windows"]}
        active = {space["output"]: space for space in workspaces if space["is_active"]}
        by_id = {space["id"]: space for space in workspaces}
        original_focus = next((space["id"] for space in workspaces if space["is_focused"]), None)
        restore = {
            output: pair["original"] for output, pair in saved.get("outputs", {}).items()
            if output in active and active[output]["id"] == pair["desktop"]
            and pair["original"] in by_id and by_id[pair["original"]]["output"] == output
        }

        if restore:
            preferred = saved.get("focused")
            targets = sorted(restore.values(), key=lambda id: id == preferred)
            next_state = {}
        else:
            outputs = {}
            for output, space in active.items():
                if space["id"] not in occupied:
                    continue
                empty = [candidate for candidate in workspaces
                         if candidate["output"] == output and candidate["id"] not in occupied]
                if empty:
                    desktop = min(empty, key=lambda candidate: (bool(candidate["name"]), candidate["idx"]))
                    outputs[output] = {"original": space["id"], "desktop": desktop["id"]}
            targets = [outputs[output]["desktop"] for output in sorted(outputs, key=lambda name: name == clicked_output)]
            next_state = {"outputs": outputs, "focused": original_focus} if outputs else {}

        for target in targets:
            focus(target)
        if not restore and clicked_output in active and clicked_output not in next_state.get("outputs", {}) and targets:
            focus(active[clicked_output]["id"])

        state.seek(0)
        state.truncate()
        json.dump(next_state, state)


if sys.argv[1] == "--toggle-desktop":
    toggle_desktop(sys.argv[2])
else:
    focus(int(sys.argv[1]))
