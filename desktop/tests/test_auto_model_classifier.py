"""Verify the pure AutoModel.js tier classifier and model/preset picker."""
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
import "modules/services/AutoModel.js" as AutoModel

ShellRoot {
    function check(condition, message) {
        if (!condition) { console.error("FAIL", message); Qt.exit(1); throw new Error(message); }
    }
    Timer {
        interval: 100; running: true
        onTriggered: {
            // Every heavy keyword class, first match wins.
            const heavyCases = [
                ["find the root cause of the crash", "root cause"],
                ["debug the worker loop and tell me why it exits early", "debug why"],
                ["there is a race condition in the pool", "race condition"],
                ["this is a deadlock between the two locks", "deadlock"],
                ["review the architecture of the parser", "architecture"],
                ["help me design a system for ingest", "design a system"],
                ["help me design the system for ingest", "design a system"],
                ["refactor across the modules", "refactor across"],
                ["split this into a multi-file change", "multi-file"],
                ["split this into a multi file change", "multi-file"],
                ["please do a security review of auth", "security review"],
                ["please run a security audit of auth", "security review"],
                ["is this vulnerable to injection", "vulnerability"],
                ["build a threat model for the API", "threat model"],
                ["migrate the database to postgres", "migrate"]
            ];
            for (let i = 0; i < heavyCases.length; i++) {
                let result = AutoModel.classifyPrompt({text: heavyCases[i][0]});
                check(result.tier === "heavy", "heavy keyword: " + heavyCases[i][0]);
                check(result.reason.indexOf(heavyCases[i][1]) >= 0,
                      "heavy reason mentions " + heavyCases[i][1] + ": " + result.reason);
            }
            // Heavy keywords beat light even for short prompts.
            let shortHeavy = AutoModel.classifyPrompt({text: "migrate this now"});
            check(shortHeavy.tier === "heavy", "short prompt with keyword is heavy");
            // Failures, retry, images, attachments.
            check(AutoModel.classifyPrompt({text: "what is 2+2?", recentFailures: 2}).tier === "heavy",
                  "two recent failures is heavy");
            check(AutoModel.classifyPrompt({text: "what is 2+2?", recentFailures: 1}).tier === "standard",
                  "one recent failure is not light");
            check(AutoModel.classifyPrompt({text: "what is 2+2?", retry: true}).tier === "heavy",
                  "retry is heavy");
            check(AutoModel.classifyPrompt({text: "what is 2+2?", imageCount: 1}).tier === "standard",
                  "images are never light");
            check(AutoModel.classifyPrompt({text: "what is 2+2?", attachmentCount: 2}).tier === "standard",
                  "attachments are never light");
            check(AutoModel.classifyPrompt({text: "```js\nlet x = 1;\n```"}).tier === "standard",
                  "code fence is never light");
            // Length boundaries.
            let s160 = new Array(161).join("a");
            let s161 = new Array(162).join("a");
            check(s160.length === 160 && s161.length === 161, "boundary lengths");
            check(AutoModel.classifyPrompt({text: s160}).tier === "light", "160 chars is light");
            check(AutoModel.classifyPrompt({text: s161}).tier === "standard", "161 chars is standard");
            let z1500 = new Array(1501).join("z");
            let z1501 = new Array(1502).join("z");
            check(z1500.length === 1500 && z1501.length === 1501, "long boundary lengths");
            check(AutoModel.classifyPrompt({text: z1500}).tier === "standard", "1500 chars is standard");
            let longResult = AutoModel.classifyPrompt({text: z1501});
            check(longResult.tier === "heavy", "1501 chars is heavy");
            // Code fence + 3 file paths boundary.
            let head = "```js\n";
            let tail = "\n```";
            let paths3 = "src/a.py b/c.js d/e.ts";
            let fence600 = head + new Array(568).join("z") + "\n" + paths3 + tail;
            let fence601 = head + new Array(569).join("z") + "\n" + paths3 + tail;
            let fence601two = head + new Array(569).join("z") + "\n" + "src/a.py b/c.js" + tail;
            check(fence600.length === 600 && fence601.length === 601, "fence boundary lengths");
            check(AutoModel.classifyPrompt({text: fence600}).tier === "standard",
                  "600 chars with code and paths is standard");
            check(AutoModel.classifyPrompt({text: fence601}).tier === "heavy",
                  "601 chars with code and 3 paths is heavy");
            check(AutoModel.classifyPrompt({text: fence601two}).tier === "standard",
                  "601 chars with code and only 2 paths is standard");
            check(AutoModel.classifyPrompt({text: new Array(602).join("z")}).tier === "standard",
                  "601 chars without code fence is standard");
            // Light and standard shapes, including an empty prompt.
            let light = AutoModel.classifyPrompt({text: "what is 2+2?"});
            check(light.tier === "light" && light.reason.length > 0, "short question is light");
            check(AutoModel.classifyPrompt({text: "translate this to french"}).tier === "light",
                  "short rewrite is light");
            // Short coding requests are normal coding, never Haiku-tier.
            const shortCoding = ["add a --verbose flag to scripts/foo.py and update the tests",
                "fix the bug in `parse()`", "rename foo to bar", "implement a retry helper",
                "why does main.qml fail to load?"];
            for (let i = 0; i < shortCoding.length; i++)
                check(AutoModel.classifyPrompt({text: shortCoding[i]}).tier === "standard",
                      "short coding request is standard: " + shortCoding[i]);
            check(AutoModel.classifyPrompt({text: "rewrite this to be shorter: the cat sat on the mat"}).tier === "light",
                  "plain rewrite stays light");
            let standardText = "Please update the login handler in auth.js so it refreshes the "
                + "session token right before expiry, then add a regression test that "
                + "covers the refresh path from start to finish.";
            check(standardText.length > 160, "standard sample is medium length");
            let standard = AutoModel.classifyPrompt({text: standardText});
            check(standard.tier === "standard", "coding request is standard");
            check(standard.reason.indexOf("normal coding") >= 0,
                  "standard reason mentions normal coding: " + standard.reason);
            check(AutoModel.classifyPrompt({text: ""}).tier === "standard", "empty prompt is standard");
            // Purity: same result twice, input never mutated.
            let pure = {text: "what is 2+2?", attachmentCount: 0, imageCount: 0,
                        recentFailures: 0, retry: false};
            let snapshot = JSON.stringify(pure);
            let first = AutoModel.classifyPrompt(pure);
            let second = AutoModel.classifyPrompt(pure);
            check(JSON.stringify(first) === JSON.stringify(second), "classify is deterministic");
            check(JSON.stringify(pure) === snapshot, "classify does not mutate input");
            check(AutoModel.AUTO_TIERS.light && AutoModel.AUTO_TIERS.standard && AutoModel.AUTO_TIERS.heavy,
                  "AUTO_TIERS metadata exported");
            // Claude model resolution and fallbacks.
            let claudeModels = [
                {modelId: "claude-haiku-4-5", name: "Claude Haiku 4.5"},
                {modelId: "claude-sonnet-4-5", name: "Claude Sonnet 4.5"},
                {modelId: "claude-opus-4-1", name: "Claude Opus 4.1"}
            ];
            let claudeSnapshot = JSON.stringify(claudeModels);
            let haiku = AutoModel.pickModel("light", "claude", claudeModels, [], "claude-sonnet-4-5");
            check(haiku.modelId === "claude-haiku-4-5" && haiku.presetId === null
                  && haiku.tierUsed === "light" && haiku.fellBack === false, "light picks haiku");
            let sonnet = AutoModel.pickModel("standard", "claude", claudeModels, [], "claude-haiku-4-5");
            check(sonnet.modelId === "claude-sonnet-4-5" && sonnet.tierUsed === "standard",
                  "standard picks sonnet");
            let opus = AutoModel.pickModel("heavy", "claude", claudeModels, [], "");
            check(opus.modelId === "claude-opus-4-1" && opus.tierUsed === "heavy", "heavy picks opus");
            let same = AutoModel.pickModel("standard", "claude", claudeModels, [], "claude-sonnet-4-5");
            check(same.modelId === "claude-sonnet-4-5" && same.reason.indexOf("already active") >= 0,
                  "current model noted as already active");
            check(JSON.stringify(AutoModel.pickModel("heavy", "claude", claudeModels, [], ""))
                  === JSON.stringify(AutoModel.pickModel("heavy", "claude", claudeModels, [], "")),
                  "pickModel is deterministic");
            check(JSON.stringify(claudeModels) === claudeSnapshot, "pickModel does not mutate sessionModels");
            let noHaiku = [claudeModels[1], claudeModels[2]];
            let fellStandard = AutoModel.pickModel("light", "claude", noHaiku, [], "");
            check(fellStandard.modelId === "claude-sonnet-4-5" && fellStandard.tierUsed === "standard"
                  && fellStandard.fellBack === true, "light falls back to standard");
            let noOpus = [claudeModels[0], claudeModels[1]];
            let heavyNoOpus = AutoModel.pickModel("heavy", "claude", noOpus, [], "");
            check(heavyNoOpus.modelId === "claude-sonnet-4-5" && heavyNoOpus.tierUsed === "standard"
                  && heavyNoOpus.fellBack === true, "heavy falls back to standard");
            let noSonnet = [claudeModels[0], claudeModels[2]];
            let standardNoSonnet = AutoModel.pickModel("standard", "claude", noSonnet, [], "");
            check(standardNoSonnet.modelId === "claude-opus-4-1" && standardNoSonnet.tierUsed === "heavy"
                  && standardNoSonnet.fellBack === true, "standard falls back to heavy");
            let onlyHaiku = [claudeModels[0]];
            let deepFall = AutoModel.pickModel("heavy", "claude", onlyHaiku, [], "");
            check(deepFall.modelId === "claude-haiku-4-5" && deepFall.tierUsed === "light"
                  && deepFall.fellBack === true, "heavy falls back to light");
            check(noHaiku.some(m => m.modelId === fellStandard.modelId)
                  && onlyHaiku.some(m => m.modelId === deepFall.modelId),
                  "only models from sessionModels are returned");
            check(AutoModel.pickModel("light", "claude", [], [], "").modelId === null,
                  "empty sessionModels leaves model unchanged");
            check(AutoModel.pickModel("light", "claude", null, [], "").modelId === null,
                  "null sessionModels leaves model unchanged");
            let bogus = AutoModel.pickModel("bogus", "claude", claudeModels, [], "");
            check(bogus.modelId === null && bogus.presetId === null, "unknown tier leaves model unchanged");
            // Codex preset resolution and fallbacks.
            let codexProfiles = [
                {id: "coding", name: "dweebo-Do"},
                {id: "deep", name: "dweebo-Deep"},
                {id: "symphony", name: "dweebo-Symphony"},
                {id: "light_coding", name: "dweebo-Light"},
                {id: "quick", name: "dweebo-Quick"},
                {id: "knowledge", name: "dweebo-Know"}
            ];
            let codexSnapshot = JSON.stringify(codexProfiles);
            let quick = AutoModel.pickModel("light", "codex", [], codexProfiles, "coding");
            check(quick.presetId === "quick" && quick.modelId === null
                  && quick.tierUsed === "light" && quick.fellBack === false, "light picks quick");
            let coding = AutoModel.pickModel("standard", "codex", [], codexProfiles, "");
            check(coding.presetId === "coding" && coding.tierUsed === "standard",
                  "standard picks coding");
            let deep = AutoModel.pickModel("heavy", "codex", [], codexProfiles, "");
            check(deep.presetId === "deep" && deep.tierUsed === "heavy", "heavy picks deep");
            check(JSON.stringify(codexProfiles) === codexSnapshot, "pickModel does not mutate profiles");
            let noQuick = [codexProfiles[0], codexProfiles[1], codexProfiles[3], codexProfiles[5]];
            let lightPreset = AutoModel.pickModel("light", "codex", [], noQuick, "");
            check(lightPreset.presetId === "light_coding" && lightPreset.tierUsed === "light"
                  && lightPreset.fellBack === false, "light falls back to the Light preset");
            let noQuickNoLight = [codexProfiles[0], codexProfiles[1], codexProfiles[5]];
            let lightStandard = AutoModel.pickModel("light", "codex", [], noQuickNoLight, "");
            check(lightStandard.presetId === "coding" && lightStandard.tierUsed === "standard"
                  && lightStandard.fellBack === true, "light falls back to standard preset");
            let noDeep = [codexProfiles[0], codexProfiles[3], codexProfiles[4], codexProfiles[5]];
            let heavyStandard = AutoModel.pickModel("heavy", "codex", [], noDeep, "");
            check(heavyStandard.presetId === "coding" && heavyStandard.tierUsed === "standard"
                  && heavyStandard.fellBack === true, "heavy falls back to standard preset");
            let noCoding = [codexProfiles[1], codexProfiles[3], codexProfiles[4]];
            let standardDeep = AutoModel.pickModel("standard", "codex", [], noCoding, "");
            check(standardDeep.presetId === "deep" && standardDeep.tierUsed === "heavy"
                  && standardDeep.fellBack === true, "standard falls back to heavy preset");
            check(AutoModel.pickModel("light", "codex", [], [], "").presetId === null,
                  "empty codexProfiles leaves preset unchanged");
            let bogusCodex = AutoModel.pickModel("bogus", "codex", [], codexProfiles, "");
            check(bogusCodex.presetId === null && bogusCodex.modelId === null,
                  "unknown tier leaves preset unchanged");
            // OpenCode model resolution: exact suffix after the last "/".
            let opencodeModels = [
                {modelId: "opencode-go/glm-5.3-flash", name: "GLM-5.3 Flash"},
                {modelId: "opencode-go/qwen3.8-flash", name: "Qwen 3.8 Flash"},
                {modelId: "opencode-go/glm-5.3", name: "GLM-5.3"},
                {modelId: "opencode-go/kimi-k3.1-pro", name: "Kimi K3.1 Pro"}
            ];
            let opencodeSnapshot = JSON.stringify(opencodeModels);
            let flash = AutoModel.pickModel("light", "opencode", opencodeModels, [], "");
            check(flash.modelId === "opencode-go/qwen3.8-flash" && flash.presetId === null
                  && flash.tierUsed === "light" && flash.fellBack === false, "light picks qwen flash");
            let glm = AutoModel.pickModel("standard", "opencode", opencodeModels, [], "opencode-go/qwen3.8-flash");
            check(glm.modelId === "opencode-go/glm-5.3" && glm.tierUsed === "standard"
                  && glm.reason.indexOf("already active") < 0,
                  "standard picks glm, not the flash substring variant");
            let kimi = AutoModel.pickModel("heavy", "opencode", opencodeModels, [], "");
            check(kimi.modelId === "opencode-go/kimi-k3.1-pro" && kimi.tierUsed === "heavy", "heavy picks kimi");
            check(JSON.stringify(opencodeModels) === opencodeSnapshot, "pickModel does not mutate opencode models");
            let noFlash = opencodeModels.filter(m => m.modelId !== "opencode-go/qwen3.8-flash");
            let flashStandard = AutoModel.pickModel("light", "opencode", noFlash, [], "");
            check(flashStandard.modelId === "opencode-go/glm-5.3" && flashStandard.tierUsed === "standard"
                  && flashStandard.fellBack === true, "light falls back to the standard model");
            check(AutoModel.pickModel("standard", "opencode", [], [], "").modelId === null
                  && AutoModel.pickModel("standard", "opencode", null, [], "").modelId === null,
                  "empty opencode models leaves model unchanged");
            let bogusOpenCode = AutoModel.pickModel("bogus", "opencode", opencodeModels, [], "");
            check(bogusOpenCode.modelId === null && bogusOpenCode.presetId === null,
                  "unknown tier leaves opencode model unchanged");
            // Claude keys (claude-opencode) never match OpenCode models.
            check(AutoModel.pickModel("standard", "claude", opencodeModels, [], "").modelId === null,
                  "claude keys do not match opencode models");
            console.log("PASS auto model classifier");
            Qt.quit();
        }
    }
}
'''


@unittest.skipUnless(shutil.which("qs"), "Quickshell required")
class AutoModelClassifierTest(unittest.TestCase):
    def test_classifier_and_picker(self):
        with tempfile.TemporaryDirectory(prefix="ai-auto-model-") as temporary:
            base = Path(temporary)
            package = base / "package"
            services = package / "modules/services"
            services.mkdir(parents=True)
            shutil.copyfile(ROOT / "modules/services/AutoModel.js", services / "AutoModel.js")
            (package / "shell.qml").write_text(SCENARIO)
            runtime = base / "runtime"
            runtime.mkdir(mode=0o700)
            environment = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QPA_PLATFORMTHEME="",
                               XDG_RUNTIME_DIR=str(runtime), XDG_CACHE_HOME=str(base / "cache"))
            result = subprocess.run(["qs", "-p", str(package), "--no-color"], env=environment,
                                    capture_output=True, text=True, timeout=15)
            output = result.stdout + result.stderr
            self.assertEqual(result.returncode, 0, output[-4000:])
            self.assertNotIn("FAIL", output)
            self.assertNotIn("TypeError", output)
            self.assertIn("PASS auto model classifier", output)


if __name__ == "__main__":
    unittest.main()
