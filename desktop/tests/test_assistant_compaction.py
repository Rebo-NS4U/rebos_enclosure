"""Verify context compaction summary building and the usage threshold trigger."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2] / 'system/apps/assistant'

SCENARIO = r'''
import QtQuick
import Quickshell
import qs.modules.services
ShellRoot {
    AiSession { id: session; sessionEnabled: false }
    function check(condition, message) {
        if (!condition) { console.error("FAIL", message); Qt.exit(1); throw new Error(message); }
    }
    Timer {
        interval: 100; running: true
        onTriggered: {
            session.currentAgentId = "deepseek";
            session.currentChat = [
                {role: "user", content: "First request that started the work."},
                {role: "assistant", content: "Done first.\n\nTask outcome: Positive — completed the setup."},
                {role: "user", content: "Second request with more detail."},
                {role: "assistant", content: "Done second.\n\nTask outcome: Positive — fixed the thing."},
                {role: "user", content: "Third request."},
                {role: "assistant", content: "Done third.\n\nTask outcome: Positive — deployed the change."},
                {role: "user", content: "Fourth request."},
                {role: "assistant", content: "Done fourth.\n\nTask outcome: Positive — verified the fix."},
                {role: "user", content: "Fifth request."},
                {role: "assistant", content: "Done fifth.\n\nTask outcome: Negative — still blocked on X."},
                {role: "user", content: "Sixth request."},
                {role: "assistant", content: "Done sixth.\n\nTask outcome: Positive — wrapped up."},
                {role: "user", content: "Newest request being replayed now."}
            ];
            const summary = session.buildContextSummary();
            check(summary.length > 0, "summary is non-empty");
            check(summary.indexOf("compacted to save tokens") !== -1, "summary has header");
            check(summary.indexOf("Assistant outcome: Positive — completed the setup.") !== -1,
                "older assistant outcome is digested");
            check(summary.indexOf("Done sixth") !== -1, "recent message is kept");
            check(summary.indexOf("Newest request being replayed now") === -1,
                "newest request is excluded from the summary");
            check(summary.length < 2000, "summary is bounded: " + summary.length);

            // Threshold trigger for context backends only.
            session.handleSessionUpdate({update: {sessionUpdate: "usage_update", used: 70, size: 100}});
            check(session.contextCompactionPending === true, "pending at threshold");
            session.handleSessionUpdate({update: {sessionUpdate: "usage_update", used: 10, size: 100}});
            check(session.contextCompactionPending === false, "clears below threshold");
            // Non-context backend never sets the flag.
            session.currentAgentId = "codex";
            session.handleSessionUpdate({update: {sessionUpdate: "usage_update", used: 95, size: 100}});
            check(session.contextCompactionPending === false, "no compaction flag for codex");
            console.log("PASS context compaction summary and threshold trigger");
            Qt.quit();
        }
    }
}
'''


@unittest.skipUnless(shutil.which("qs"), "Quickshell required")
class AssistantCompactionTest(unittest.TestCase):
    def test_compaction_summary_and_trigger(self):
        with tempfile.TemporaryDirectory(prefix="ai-compaction-") as temporary:
            base = Path(temporary)
            package = base / "package"
            shutil.copytree(Path(__file__).parent / "fixtures/ai_sidebar", package)
            for relative in ("modules/services/AiSession.qml", "modules/services/AiQuestions.js",
                             "modules/services/DweeboDefaults.js", "modules/services/AutoModel.js"):
                target = package / relative
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(ROOT / relative, target)
            (package / "shell.qml").write_text(SCENARIO)
            chats = base / "chats"
            chats.mkdir()
            runtime = base / "runtime"
            runtime.mkdir(mode=0o700)
            environment = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QPA_PLATFORMTHEME="",
                               XDG_RUNTIME_DIR=str(runtime), XDG_CACHE_HOME=str(base / "cache"),
                               DWEEBO_TEST_CHAT_DIR=str(chats))
            result = subprocess.run(["qs", "-p", str(package), "--no-color"], env=environment,
                                    capture_output=True, text=True, timeout=8)
            output = result.stdout + result.stderr
            self.assertEqual(result.returncode, 0, output[-4000:])
            self.assertNotIn("FAIL", output)
            self.assertNotIn("TypeError", output)
            self.assertIn("PASS context compaction summary and threshold trigger", output)


if __name__ == "__main__":
    unittest.main()
