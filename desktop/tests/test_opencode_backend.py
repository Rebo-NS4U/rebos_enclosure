"""Verify the OpenCode backend's agent entry, usage wiring and usage helper."""
import importlib.util
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout

ROOT = Path(__file__).resolve().parents[2] / 'system/apps/assistant'
SCRIPT = ROOT / 'scripts/claude_opencode_usage.py'
spec = importlib.util.spec_from_file_location('claude_opencode_usage', SCRIPT)
usage = importlib.util.module_from_spec(spec)
spec.loader.exec_module(usage)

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
            // The agent entry launches OpenCode's own ACP server.
            const agent = session.findAgent("opencode");
            check(agent && agent.name === "OpenCode", "opencode agent exists");
            check(agent.command.join(" ").indexOf("opencode acp") !== -1, "opencode ACP command");
            check(agent.installHint.indexOf("opencode auth login") !== -1, "opencode install hint");
            // Labels and the default usage summary.
            session.currentAgentId = "opencode";
            check(session.usageBackendLabel === "OpenCode", "usage label: " + session.usageBackendLabel);
            check(session.planUsageSummary === "OpenCode: connected", "default summary: " + session.planUsageSummary);
            check(session.showsContextUsage === true, "opencode shows context usage");
            check(session.contextUsageSummary().indexOf("OpenCode: ") === 0, "context label");
            // An ACP usage_update feeds the context usage display like Claude.
            session.handleSessionUpdate({update: {sessionUpdate: "usage_update", used: 12500, size: 131072,
                cost: {amount: 0.42, currency: "USD"}}});
            check(session.contextUsageSummary() === "OpenCode: 12500 / 131072 tokens (10%)",
                "usage_update summary: " + session.contextUsageSummary());
            // The usage helper payload for the plain OpenCode backend.
            session.applyPlanUsage({kind: "opencode", checkedAt: 1700000000,
                opencode: {windows: [{label: "5-hour", usedPercent: 29, limited: false, resetsAt: "2026-11-25T18:00:00Z"},
                                     {label: "Weekly", usedPercent: 58, limited: false}]},
                today: {sessions: 2, steps: 5, input: 1200, output: 300, reasoning: 40, cacheRead: 8000,
                        toolCalls: 9, toolFailures: 1, models: []},
                errors: {}});
            check(session.planUsageSummary === "Go 5h 71% left · wk 42%",
                "go summary: " + session.planUsageSummary);
            check(session.planUsageDetails.indexOf("OpenCode Go") === 0, "details header");
            check(session.planUsageDetails.indexOf("29% used") !== -1, "window line");
            check(session.planUsageDetails.indexOf("OpenCode today: 5 steps in 2 sessions") !== -1, "stats line");
            check(session.planUsageDetails.indexOf("This session: 12.5k / 131.1k context tokens (10%) · $0.42 API-equivalent") !== -1,
                "session context line");
            // Mode routes and the current mode come with the plain backend too.
            session.applyPlanUsage({kind: "opencode", checkedAt: 1700000000,
                opencode: {windows: [{label: "5-hour", usedPercent: 29, limited: false, resetsAt: "2026-11-25T18:00:00Z"}]},
                today: {sessions: 1, steps: 2, input: 10, output: 5, reasoning: 0, cacheRead: 0,
                        toolCalls: 0, toolFailures: 0, models: []},
                modes: {executor: {model: "opencode-go/glm-5.3", name: "GLM-5.3"},
                        quick: {model: "opencode-go/qwen3.8-flash", name: "Qwen 3.8 Flash"},
                        "design-step": {model: "opencode-go/kimi-k3.1-pro", name: "Kimi K3.1 Pro"}},
                errors: {}});
            check(session.planUsageDetails.indexOf("Modes\n  Code → GLM-5.3") !== -1
                && session.planUsageDetails.indexOf("(design) steps → Kimi K3.1 Pro") !== -1
                && session.planUsageDetails.indexOf("Current mode: Code · GLM-5.3 · Idle") !== -1, "mode routes and the current mode are listed");
            session.trackOpenCodeRun({toolCallId: "t9", status: "pending",
                rawInput: {command: "opencode run --standalone --agent quick \"Execute .plans/a.md\""}});
            check(session.openCodeActiveMode === "quick" && session.openCodeModeText === "Quick · Qwen 3.8 Flash"
                && session.openCodeModeState.indexOf("Running") === 0, "delegated runs update the mode chip");
            check(session.usesOpenCodeModes && !session.isClaudeOpenCode && session.openCodeRuns.length === 0,
                "plain OpenCode uses the OpenCode activity tab without the Claude tab");
            check(session.findAgent("opencode").description.indexOf("plan and review") !== -1
                && session.findAgent("opencode").installHint.indexOf("research agents") !== -1,
                "agent entry describes the planner workflow");
            // A failed helper reports the source without inventing numbers.
            session.applyPlanUsage({kind: "opencode", checkedAt: 1700000000, errors: {opencode: "not installed"}});
            check(session.planUsageSummary === "Usage unavailable", "unavailable summary");
            check(session.planUsageDetails.indexOf("Unavailable: not installed") !== -1, "unavailable details");
            // Other backends keep their own summary on switch.
            session.currentAgentId = "codex";
            check(session.planUsageSummary === "Codex remaining: not checked", "codex summary after switch");
            console.log("PASS opencode backend agent, usage and labels");
            Qt.quit();
        }
    }
}
'''


class OpenCodeUsageHelperTest(unittest.TestCase):
    LIMITS = json.dumps({"data": {"go": {
        "rolling": {"percent": 29, "limited": False, "resetsAt": "2026-11-25T18:00:00Z"},
        "weekly": {"percent": 58, "limited": False}}}})
    STATS = json.dumps({"data": {"sessions": 2, "steps": 5, "tokens": {"input": 1200, "output": 300},
                                 "tools": {"totals": {"calls": 9, "failed": 1}}}})

    def collect_with_fake_opencode(self, opencode_only):
        calls = []

        def fake_run(command, timeout):
            calls.append(command)
            if "experimental.usage.limits" in command:
                return self.LIMITS
            if "experimental.session.stats" in command:
                return self.STATS
            raise AssertionError("unexpected command " + " ".join(command))

        def fake_modes():
            return {"executor": {"model": "opencode-go/glm-5.3", "name": "GLM-5.3"},
                    "design-step": {"model": "opencode-go/kimi-k3.1-pro", "name": "Kimi K3.1 Pro"}}

        original = (usage.run, usage.opencode_modes)
        usage.run = fake_run
        usage.opencode_modes = fake_modes
        try:
            return usage.collect(opencode_only), calls
        finally:
            usage.run, usage.opencode_modes = original

    def test_opencode_mode_skips_claude_and_reads_modes(self):
        result, calls = self.collect_with_fake_opencode(True)
        self.assertEqual(result["kind"], "opencode")
        self.assertEqual(result["errors"], {})
        self.assertNotIn("claude", result)
        self.assertEqual(result["modes"]["executor"]["name"], "GLM-5.3")
        self.assertEqual(result["modes"]["design-step"]["name"], "Kimi K3.1 Pro")
        windows = result["opencode"]["windows"]
        self.assertEqual(windows[0]["usedPercent"], 29)
        self.assertEqual(windows[0]["label"], "5-hour")
        self.assertEqual(windows[1]["usedPercent"], 58)
        self.assertEqual(result["today"]["steps"], 5)
        self.assertEqual(result["today"]["toolCalls"], 9)
        self.assertEqual(result["week"]["sessions"], 2)
        for command in calls:
            self.assertNotIn("claude", command)
            self.assertNotIn("opencode.json", " ".join(command))

    def test_full_mode_keeps_claude(self):
        def fake_run(command, timeout):
            if command[0] == "claude":
                return json.dumps({"result": "Current 5-hour: 42% used · resets 5:00 PM\nLast 24h · 3 requests · 1 sessions"})
            if "experimental.usage.limits" in command:
                return self.LIMITS
            if "experimental.session.stats" in command:
                return self.STATS
            raise AssertionError("unexpected command " + " ".join(command))

        original = usage.run
        usage.run = fake_run
        try:
            result = usage.collect(False)
        finally:
            usage.run = original
        self.assertEqual(result["kind"], "claude-opencode")
        self.assertIn("claude", result)
        self.assertIn("modes", result)
        self.assertEqual(result["claude"]["windows"][0]["usedPercent"], 42.0)

    def test_cache_paths_are_separate(self):
        with tempfile.TemporaryDirectory() as runtime:
            original = os.environ.get("XDG_RUNTIME_DIR")
            os.environ["XDG_RUNTIME_DIR"] = runtime
            try:
                self.assertEqual(usage.cache_path(False),
                                 str(Path(runtime) / "dweebo-claude-opencode-usage.json"))
                self.assertEqual(usage.cache_path(True),
                                 str(Path(runtime) / "dweebo-opencode-usage.json"))
            finally:
                if original is None:
                    os.environ.pop("XDG_RUNTIME_DIR", None)
                else:
                    os.environ["XDG_RUNTIME_DIR"] = original

    def test_main_opencode_flag_collects_and_caches(self):
        with tempfile.TemporaryDirectory() as runtime:
            original = {
                "env": os.environ.get("XDG_RUNTIME_DIR"),
                "collect": usage.collect,
                "argv": sys.argv,
            }
            os.environ["XDG_RUNTIME_DIR"] = runtime
            collected = []

            def fake_collect(opencode_only=False):
                collected.append(opencode_only)
                return {"kind": "opencode", "checkedAt": 1, "errors": {}}

            usage.collect = fake_collect
            sys.argv = ["claude_opencode_usage.py", "--opencode"]
            try:
                buffer = io.StringIO()
                with redirect_stdout(buffer):
                    usage.main()
            finally:
                usage.collect = original["collect"]
                sys.argv = original["argv"]
                if original["env"] is None:
                    os.environ.pop("XDG_RUNTIME_DIR", None)
                else:
                    os.environ["XDG_RUNTIME_DIR"] = original["env"]
            self.assertEqual(collected, [True])
            self.assertEqual(json.loads(buffer.getvalue())["kind"], "opencode")
            self.assertTrue((Path(runtime) / "dweebo-opencode-usage.json").exists())


@unittest.skipUnless(shutil.which("qs"), "Quickshell required")
class OpenCodeBackendSessionTest(unittest.TestCase):
    def test_opencode_agent_usage_wiring(self):
        with tempfile.TemporaryDirectory(prefix="opencode-backend-") as temporary:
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
            self.assertIn("PASS opencode backend agent, usage and labels", output)


if __name__ == "__main__":
    unittest.main()
