"""Verify auto model tier switching through the real dispatch path."""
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
    // Reply to the recorded set_config_option as if the backend applied (or,
    // with a stale value, refused) the requested setting.
    function confirmOption(value) {
        let options = JSON.parse(JSON.stringify(session.sessionConfigOptions));
        for (let i = 0; i < options.length; i++) {
            if (options[i].id === session.syntheticEnvelope.params.configId)
                options[i].currentValue = value;
        }
        session.handleResponse({id: session.syntheticEnvelope.id, result: {configOptions: options}});
    }
    function queue(text) {
        session.currentChat = [{role: "user", content: text}];
        session.queuedPrompt = {text: text, attachments: []};
        session.dispatchQueuedPrompt();
    }
    function endTurn() {
        session.activePromptRequestId = -1;
        session.agentTurnActive = false;
    }
    Timer {
        interval: 100; running: true
        onTriggered: {
            // Claude setup: three tiers offered, currently on Sonnet.
            session.currentAgentId = "claude";
            session.sessionReady = true;
            session.currentSessionId = "auto-model-test";
            session.sessionModels = [
                {modelId: "claude-3-5-haiku", name: "Haiku"},
                {modelId: "claude-3-7-sonnet", name: "Sonnet"},
                {modelId: "claude-4-opus", name: "Opus"}
            ];
            session.sessionConfigOptions = [{
                id: "model", category: "model", currentValue: "claude-3-7-sonnet",
                options: [
                    {value: "claude-3-5-haiku", name: "Haiku"},
                    {value: "claude-3-7-sonnet", name: "Sonnet"},
                    {value: "claude-4-opus", name: "Opus"}
                ]
            }];
            session.currentSessionModelId = "claude-3-7-sonnet";
            session.autoModel = true;

            // Light prompt: haiku before the turn is sent.
            queue("what is 2+2?");
            check(session.syntheticEnvelope.method === "session/set_config_option",
                "light prompt switches the model first");
            check(session.syntheticEnvelope.params.value === "claude-3-5-haiku",
                "light prompt picks haiku: " + session.syntheticEnvelope.params.value);
            check(session.queuedPrompt !== null, "prompt waits for the switch confirmation");
            check(session.autoModelSwitchPending === "claude-3-5-haiku", "auto switch pending marker");
            check(session.autoModelDecision.indexOf("Haiku") >= 0,
                "decision names the haiku tier: " + session.autoModelDecision);
            confirmOption("claude-3-5-haiku");
            check(session.syntheticEnvelope.method === "session/prompt",
                "prompt follows the confirmed switch");
            check(session.queuedPrompt === null, "queued prompt consumed");
            check(session.currentSessionModelId === "claude-3-5-haiku", "model switched to haiku");
            check(session.modelTurnCounts["claude-3-5-haiku"] === 1, "haiku turn counted");
            check(session.autoModelMix["claude-3-5-haiku"] === 1, "auto mix counts the haiku turn");
            check(session.currentChat[0].autoModel && session.currentChat[0].autoModel.modelId === "claude-3-5-haiku",
                "user message carries the per-turn decision");
            endTurn();

            // Heavy prompt: opus, a different tier model than the light pick.
            queue("find the root cause of this race condition across the module and propose an architecture fix");
            check(session.syntheticEnvelope.method === "session/set_config_option",
                "heavy prompt switches the model first");
            check(session.syntheticEnvelope.params.value === "claude-4-opus",
                "heavy prompt picks opus: " + session.syntheticEnvelope.params.value);
            check(session.syntheticEnvelope.params.value !== "claude-3-5-haiku",
                "light and heavy prompts pick different models");
            confirmOption("claude-4-opus");
            check(session.syntheticEnvelope.method === "session/prompt", "heavy prompt sent after switch");
            check(session.currentSessionModelId === "claude-4-opus", "model switched to opus");
            check(session.modelTurnCounts["claude-4-opus"] === 1, "opus turn counted");
            endTurn();

            // Auto off: no switch request at all, model unchanged.
            session.autoModel = false;
            session.currentSessionModelId = "claude-3-7-sonnet";
            queue("what is 2+2?");
            check(session.syntheticEnvelope.method === "session/prompt", "auto off sends without a switch");
            check(session.currentSessionModelId === "claude-3-7-sonnet", "model unchanged with auto off");
            endTurn();
            queue("find the root cause of this race condition across the module and propose an architecture fix");
            check(session.syntheticEnvelope.method === "session/prompt", "heavy prompt also sends directly");
            check(session.currentSessionModelId === "claude-3-7-sonnet", "model still unchanged");
            check(session.modelTurnCounts["claude-3-7-sonnet"] === 2, "sonnet turns counted");
            check(session.autoModelMix["claude-3-7-sonnet"] === undefined,
                "auto mix ignores manual-mode turns");
            endTurn();

            // A manual pick overrides auto model for the session.
            session.autoModel = true;
            session.setSessionModel("claude-4-opus");
            check(session.autoModelOverridden === true, "manual pick overrides auto model");
            check(session.syntheticEnvelope.params.value === "claude-4-opus", "manual pick requests opus");
            confirmOption("claude-4-opus");
            check(session.currentSessionModelId === "claude-4-opus", "manual pick confirmed");
            queue("what is 2+2?");
            check(session.syntheticEnvelope.method === "session/prompt", "override skips the auto pick");
            check(session.currentSessionModelId === "claude-4-opus", "override keeps the manual model");
            check(session.modelTurnCounts["claude-4-opus"] === 2, "override turn counted on the manual model");
            check(session.autoModelMix["claude-4-opus"] === 1, "override turns stay out of the auto mix");
            endTurn();

            // A switch the backend does not confirm still sends on the current model.
            session.autoModelOverridden = false;
            session.currentSessionModelId = "claude-3-7-sonnet";
            queue("find the root cause of this race condition across the module and propose an architecture fix");
            check(session.syntheticEnvelope.params.value === "claude-4-opus", "auto pick resumes after re-enabling");
            confirmOption("claude-3-7-sonnet");
            check(session.syntheticEnvelope.method === "session/prompt", "failed switch still sends the turn");
            check(session.currentSessionModelId === "claude-3-7-sonnet", "model unchanged after failed switch");
            check(session.autoModelDecision.indexOf("auto switch failed") >= 0,
                "failure recorded in the decision: " + session.autoModelDecision);
            check(session.queuedPrompt === null, "queued prompt consumed after the fallback");
            check(session.modelTurnCounts["claude-3-7-sonnet"] === 3, "failed switch counts on the current model");
            endTurn();

            // A real send flags the turn as loading before dispatch; the auto
            // switch must still go through.
            session.isLoading = true;
            session.agentTurnActive = true;
            session.autoModelOverridden = false;
            queue("find the root cause of this race condition across the module and propose an architecture fix");
            check(session.syntheticEnvelope.method === "session/set_config_option" || session.syntheticEnvelope.method === "session/set_model",
                "auto switch is requested while the send is loading: " + session.syntheticEnvelope.method);
            session.pendingSessionModelId = "";
            session.autoModelSwitchPending = "";
            session.queuedPrompt = null;
            session.isLoading = false;
            endTurn();

            // No switch while a turn is active.
            session.agentTurnActive = true;
            queue("what is 2+2?");
            check(session.syntheticEnvelope.method === "session/prompt", "no switch request while busy");
            check(session.currentSessionModelId === "claude-3-7-sonnet", "model unchanged while busy");
            check(session.autoModelDecision.indexOf("auto switch failed") >= 0,
                "busy fallback recorded: " + session.autoModelDecision);
            check(session.modelTurnCounts["claude-3-7-sonnet"] === 4, "busy turn counts on the current model");
            endTurn();

            // Codex: light -> Quick, heavy -> Deep, through the preset gate.
            session.currentAgentId = "codex";
            session.autoModel = true;
            session.autoModelOverridden = false;
            session.codexPreset = "deep";
            session.sessionConfigOptions = [
                {id: "model", category: "model", currentValue: "gpt-6.2-astra",
                 options: [{value: "gpt-6.2-astra", name: "Astra"}, {value: "gpt-6.1-terra", name: "Terra"}]},
                {id: "reasoning_effort", currentValue: "medium", options: [{value: "medium"}, {value: "low"}]},
                {id: "verbosity", currentValue: "low", options: [{value: "low"}]},
                {id: "reasoning_summary", currentValue: "none", options: [{value: "none"}]}
            ];
            queue("what is 2+2?");
            check(session.syntheticEnvelope.method === "session/set_config_option",
                "light prompt starts the Quick preset switch");
            check(session.syntheticEnvelope.params.configId === "model"
                && session.syntheticEnvelope.params.value === "gpt-6.1-terra",
                "Quick preset model requested: " + JSON.stringify(session.syntheticEnvelope.params));
            confirmOption("gpt-6.1-terra");
            check(session.syntheticEnvelope.params.configId === "reasoning_effort"
                && session.syntheticEnvelope.params.value === "low", "Quick effort follows");
            confirmOption("low");
            check(session.codexPreset === "quick", "codex preset switched to Quick");
            check(session.syntheticEnvelope.method === "session/prompt", "prompt follows the Quick preset");
            check(session.modelTurnCounts["quick"] === 1, "Quick turn counted");
            check(session.autoModelDecision.indexOf("Quick") >= 0,
                "decision names Quick: " + session.autoModelDecision);
            endTurn();
            queue("find the root cause of this race condition across the module and propose an architecture fix");
            check(session.syntheticEnvelope.params.value === "gpt-6.2-astra",
                "heavy prompt switches to Deep's model");
            confirmOption("gpt-6.2-astra");
            check(session.syntheticEnvelope.params.value === "medium", "Deep effort follows");
            confirmOption("medium");
            check(session.codexPreset === "deep", "codex preset switched to Deep");
            check(session.syntheticEnvelope.method === "session/prompt", "prompt follows the Deep preset");
            check(session.modelTurnCounts["deep"] === 1, "Deep turn counted");
            check(session.modelTurnCounts["quick"] === 1 && session.modelTurnCounts["deep"] === 1,
                "codex mix distinguishes Quick and Deep");
            endTurn();

            // OpenCode: light -> qwen3.8-flash, standard -> glm-5.3 (never the
            // flash substring variant), heavy -> kimi-k3.1-pro.
            session.currentAgentId = "opencode";
            session.autoModel = true;
            session.autoModelOverridden = false;
            session.sessionModels = [
                {modelId: "opencode-go/glm-5.3-flash", name: "GLM-5.3 Flash"},
                {modelId: "opencode-go/qwen3.8-flash", name: "Qwen 3.8 Flash"},
                {modelId: "opencode-go/glm-5.3", name: "GLM-5.3"},
                {modelId: "opencode-go/kimi-k3.1-pro", name: "Kimi K3.1 Pro"}
            ];
            session.sessionConfigOptions = [{
                id: "model", category: "model", currentValue: "opencode-go/glm-5.3",
                options: [
                    {value: "opencode-go/glm-5.3-flash", name: "GLM-5.3 Flash"},
                    {value: "opencode-go/qwen3.8-flash", name: "Qwen 3.8 Flash"},
                    {value: "opencode-go/glm-5.3", name: "GLM-5.3"},
                    {value: "opencode-go/kimi-k3.1-pro", name: "Kimi K3.1 Pro"}
                ]
            }];
            session.currentSessionModelId = "opencode-go/glm-5.3";
            queue("what is 2+2?");
            check(session.syntheticEnvelope.method === "session/set_config_option",
                "light prompt switches the OpenCode model first");
            check(session.syntheticEnvelope.params.value === "opencode-go/qwen3.8-flash",
                "light prompt picks qwen flash: " + session.syntheticEnvelope.params.value);
            confirmOption("opencode-go/qwen3.8-flash");
            check(session.syntheticEnvelope.method === "session/prompt", "prompt follows the OpenCode switch");
            check(session.currentSessionModelId === "opencode-go/qwen3.8-flash", "model switched to qwen flash");
            endTurn();
            queue("Please update the login handler in auth.js so it refreshes the "
                + "session token right before expiry, then add a regression test that "
                + "covers the refresh path from start to finish.");
            check(session.syntheticEnvelope.params.value === "opencode-go/glm-5.3",
                "standard prompt picks glm, not the flash variant: " + session.syntheticEnvelope.params.value);
            confirmOption("opencode-go/glm-5.3");
            check(session.currentSessionModelId === "opencode-go/glm-5.3", "model switched back to glm");
            endTurn();
            queue("find the root cause of this race condition across the module and propose an architecture fix");
            check(session.syntheticEnvelope.params.value === "opencode-go/kimi-k3.1-pro",
                "heavy prompt picks kimi: " + session.syntheticEnvelope.params.value);
            confirmOption("opencode-go/kimi-k3.1-pro");
            check(session.currentSessionModelId === "opencode-go/kimi-k3.1-pro", "model switched to kimi");
            check(session.autoModelDecision.indexOf("Kimi") >= 0,
                "decision names kimi: " + session.autoModelDecision);
            check(session.modelTurnCounts["opencode-go/kimi-k3.1-pro"] === 1, "kimi turn counted");
            endTurn();
            console.log("PASS auto model tier switching across backends");
            Qt.quit();
        }
    }
}
'''


def build_scenario_package(base):
    package = base / "package"
    shutil.copytree(Path(__file__).parent / "fixtures/ai_sidebar", package)
    for relative in ("modules/services/AiSession.qml", "modules/services/AiQuestions.js",
                     "modules/services/DweeboDefaults.js", "modules/services/AutoModel.js"):
        target = package / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / relative, target)
    # Stub only process I/O; keep the real request, config and reply handling.
    service = package / "modules/services/AiSession.qml"
    source = service.read_text()
    start = source.index("    function restartAgentProcess() {")
    end = source.index("    function ensureConnection(", start)
    source = source[:start] + """    property int syntheticRestarts: 0
    function restartAgentProcess() { syntheticRestarts++; }

""" + source[end:]
    start = source.index("    function sendEnvelope(envelope) {")
    end = source.index("    function sendRequest(", start)
    source = source[:start] + """    property var syntheticEnvelope: ({})
    property bool syntheticTransportWorks: true
    function sendEnvelope(envelope) {
        syntheticEnvelope = envelope;
        return syntheticTransportWorks;
    }

""" + source[end:]
    service.write_text(source)
    (package / "shell.qml").write_text(SCENARIO)
    return package


@unittest.skipUnless(shutil.which("qs"), "Quickshell required")
class AssistantAutoModelTest(unittest.TestCase):
    def test_auto_model_tier_switching(self):
        with tempfile.TemporaryDirectory(prefix="ai-auto-model-") as temporary:
            base = Path(temporary)
            build_scenario_package(base)
            chats = base / "chats"
            chats.mkdir()
            runtime = base / "runtime"
            runtime.mkdir(mode=0o700)
            environment = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QPA_PLATFORMTHEME="",
                               XDG_RUNTIME_DIR=str(runtime), XDG_CACHE_HOME=str(base / "cache"),
                               DWEEBO_TEST_CHAT_DIR=str(chats))
            result = subprocess.run(["qs", "-p", str(base / "package"), "--no-color"], env=environment,
                                    capture_output=True, text=True, timeout=12)
            output = result.stdout + result.stderr
            self.assertEqual(result.returncode, 0, output[-4000:])
            self.assertNotIn("FAIL", output)
            self.assertNotIn("TypeError", output)
            self.assertIn("PASS auto model tier switching across backends", output)


if __name__ == "__main__":
    unittest.main()
