"""Verify the OpenCode live log tails output, strips ANSI, caps lines and follows until scrolled."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

APP = Path(__file__).resolve().parents[2] / 'system/apps/assistant'

SCENARIO = r'''
import QtQuick
import Quickshell
import qs.modules.sidebar
ShellRoot {
    function check(condition, message) {
        if (!condition) { console.error("FAIL", message); Qt.exit(1); throw new Error(message); }
    }
    function makeRun(id, mode, status, output) { return {id: id, mode: mode, status: status, output: output, task: "", command: ""}; }
    AssistantOpenCodeLog { id: log; width: 400 }
    Timer {
        interval: 50; running: true
        onTriggered: {
            check(log.logText === "" && log.run === null, "empty state has no run");
            let output = "";
            for (let i = 1; i <= 50; i++) output += "line " + i + "\n";
            log.runs = [makeRun("a", "executor", "in_progress", output)];
            check(log.logText.split("\n").length === 50 && log.logText.endsWith("line 50"), "short output shown whole");
            // ANSI colour, cursor and OSC sequences are stripped; carriage-return progress keeps the last frame.
            log.runs = [makeRun("a", "executor", "in_progress", "\x1b[31mred\x1b[0m \x1b[1;32mgreen\x1b[0m\x1b]0;title\x07\nprog 1\rprog 2\n")];
            check(log.logText === "red green\nprog 2", "ansi stripped: " + JSON.stringify(log.logText));
            // The cap keeps only the newest lines.
            output = "";
            for (let i = 1; i <= 1000; i++) output += "row " + i + "\n";
            log.runs = [makeRun("a", "executor", "in_progress", output)];
            let lines = log.logText.split("\n");
            check(lines.length === 200, "line cap: " + lines.length);
            check(lines[0] === "row 801" && lines[199] === "row 1000", "tail kept: " + lines[0]);
            check(log.follow && log.view.contentY + log.view.height >= log.view.contentHeight - 2, "follows newest line");
            // New chunks keep following.
            log.runs = [makeRun("a", "executor", "in_progress", output + "row 1001\n")];
            check(log.logText.endsWith("row 1001") && log.view.contentY + log.view.height >= log.view.contentHeight - 2, "follows chunk");
            // A manual scroll up turns follow off and later chunks do not move the view.
            log.view.contentY = 0;
            check(!log.follow, "follow off after manual scroll");
            log.runs = [makeRun("a", "executor", "in_progress", output + "row 1001\nrow 1002\n")];
            check(log.logText.endsWith("row 1002") && log.view.contentY === 0, "paused view stays put");
            // Jump to latest resumes following.
            log.jumpToLatest();
            check(log.follow && log.view.contentY + log.view.height >= log.view.contentHeight - 2, "jump resumes follow");
            // Default pick: newest live run; a finished run is shown read-only when none is live.
            log.runs = [makeRun("a", "executor", "completed", "old\n"), makeRun("b", "ui", "in_progress", "new\n"),
                        makeRun("c", "quick", "failed", "bad\n")];
            check(log.run.id === "b" && log.logText === "new", "newest live run is default");
            log.selectedId = "a";
            check(log.run.id === "a" && log.logText === "old", "selector picks a run");
            log.selectedId = "";
            log.runs = [makeRun("a", "executor", "completed", "old\n"), makeRun("c", "quick", "failed", "bad\n")];
            check(log.run.id === "c" && !log.live && log.logText === "bad", "latest finished run when none live");
            console.log("PASS opencode live log");
            Qt.quit();
        }
    }
}
'''


@unittest.skipUnless(shutil.which('qs'), 'Quickshell required')
class AssistantOpenCodeLogTest(unittest.TestCase):
    def test_live_log(self):
        with tempfile.TemporaryDirectory(prefix='opencode-log-') as temporary:
            root = Path(temporary)
            for directory in ('modules', 'config', 'assets'):
                shutil.copytree(APP / directory, root / directory)
            (root / 'shell.qml').write_text(SCENARIO)
            (root / 'runtime').mkdir(mode=0o700)
            environment = dict(os.environ, HOME=str(root), XDG_RUNTIME_DIR=str(root / 'runtime'),
                               QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software',
                               QT_QPA_PLATFORMTHEME='basic')
            for key, directory in [('XDG_CONFIG_HOME', 'config-home'), ('XDG_CACHE_HOME', 'cache'),
                                   ('XDG_DATA_HOME', 'data'), ('XDG_STATE_HOME', 'state')]:
                environment[key] = str(root / directory)
            for key in ('DISPLAY', 'WAYLAND_DISPLAY', 'DBUS_SESSION_BUS_ADDRESS'):
                environment.pop(key, None)
            result = subprocess.run(['qs', '-p', str(root), '--no-color'], env=environment,
                                    capture_output=True, text=True, timeout=30)
            output = result.stdout + result.stderr
            self.assertEqual(result.returncode, 0, output)
            self.assertIn('PASS opencode live log', output)


if __name__ == '__main__':
    unittest.main()
