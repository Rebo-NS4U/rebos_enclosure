"""Verify token usage labels, summaries and updates for every agent and backend."""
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
            // Label and default summary for every backend, including free agents.
            const cases = [
                ["codex", "Codex", false, "Codex remaining: not checked"],
                ["google", "Codex", false, "Gemini: Ready"],
                ["free-openrouter", "Codex", false, "Codex remaining: not checked"],
                ["deepseek", "DeepSeek", true, "DeepSeek: connected"],
                ["ollama", "Ollama", true, "Ollama: connected"]
            ];
            for (const [agent, label, context, summary] of cases) {
                session.currentAgentId = agent;
                check(session.usageBackendLabel === label, agent + " label");
                check(session.usesContextUsage === context, agent + " context usage");
                check(session.planUsageSummary === summary, agent + " default summary: " + session.planUsageSummary);
            }
            // usage_update events flow through the real session-update handler.
            session.currentAgentId = "deepseek";
            session.currentSessionId = "token-usage-test";
            session.handleSessionUpdate({sessionId: "token-usage-test",
                update: {sessionUpdate: "usage_update", used: 12500, size: 131072}});
            check(session.contextUsed === 12500 && session.contextSize === 131072, "usage_update sets context");
            check(session.contextUsageSummary() === "DeepSeek: 12500 / 131072 tokens (10%)",
                "percent rounding: " + session.contextUsageSummary());
            session.handleSessionUpdate({update: {sessionUpdate: "usage_update", used: 1, size: 3,
                cost: {amount: 0.042, currency: "USD"}}});
            check(session.contextUsageSummary() === "DeepSeek: 1 / 3 tokens (33%)",
                "percent rounding up: " + session.contextUsageSummary());
            check(session.sessionCost === 0.042 && session.sessionCostCurrency === "USD", "cost fields");
            // Switching backends must never relabel the previous provider's tokens.
            session.currentAgentId = "ollama";
            check(session.contextUsed === 0 && session.contextSize === 0, "reset on backend switch");
            check(session.planUsageSummary === "Ollama: connected", "ollama summary after reset");
            session.handleSessionUpdate({update: {sessionUpdate: "usage_update", used: 2048, size: 32768}});
            check(session.contextUsageSummary() === "Ollama: 2048 / 32768 tokens (6%)",
                "ollama summary: " + session.contextUsageSummary());
            // Quota backends keep the plan-usage path.
            session.currentAgentId = "codex";
            session.applyPlanUsage({limits: [{name: "Pro 5h", windows: [
                {kind: "primary", usedPercent: 40, windowDurationMins: 300}]}], checkedAt: 1700000000});
            check(session.planUsageSummary === "Pro 5h 5h: 60% left", "codex quota summary: " + session.planUsageSummary);
            console.log("PASS token usage labels, summaries and updates for every backend");
            Qt.quit();
        }
    }
}
'''


@unittest.skipUnless(shutil.which("qs"), "Quickshell required")
class AssistantTokenUsageTest(unittest.TestCase):
    def test_token_usage_across_backends(self):
        with tempfile.TemporaryDirectory(prefix="ai-token-usage-") as temporary:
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
            self.assertIn("PASS token usage labels, summaries and updates for every backend", output)


if __name__ == "__main__":
    unittest.main()
