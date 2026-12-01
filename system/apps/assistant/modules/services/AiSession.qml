import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import "AiQuestions.js" as Questions
import "DweeboDefaults.js" as Defaults
import "AutoModel.js" as AutoModel
import qs.modules.services

// ACP client and chat-state adapter for the assistant sidebar.
//
// Codex runs through its local ACP adapter and owns authentication, models,
// tools, permissions, and conversation context. The systemd user bridge owns
// its lifetime; this client and its stdio relay can be replaced at any time.
Scope {
    id: root

    property string channelId: "default"
    property string preferredAgentId: ""
    readonly property bool isCodex: currentAgentId === "codex"
    // Claude + OpenCode reuses the Claude Code backend with a planner/executor workflow.
    readonly property bool isClaudeOpenCode: currentAgentId === "claude-opencode"
    // Codex + OpenCode runs the same workflow on the Codex backend. Codex ACP
    // has no system-prompt append, so the workflow text rides with the
    // per-turn standing preferences instead (see dispatchQueuedPrompt).
    readonly property bool isCodexOpenCode: currentAgentId === "codex-opencode"
    readonly property bool isOpenCode: currentAgentId === "opencode"
    // Both planner backends (Claude or Codex + OpenCode) share the workflow.
    readonly property bool isPlannerOpenCode: isClaudeOpenCode || isCodexOpenCode
    // Both OpenCode backends share the planner/executor workflow and mode tracking.
    readonly property bool usesOpenCodeModes: isPlannerOpenCode || isOpenCode
    // Prompt Writer is a per-chat role on Claude Code, Codex or DeepSeek.
    property bool promptWriter: false
    readonly property var promptWriterEngines: ["claude", "codex", "deepseek"]
    readonly property bool isPromptWriter: promptWriter && promptWriterEngines.indexOf(currentAgentId) >= 0
    readonly property bool isClaude: currentAgentId === "claude" || isClaudeOpenCode
    // Start with Do; named per-chat choices still survive restoration.
    readonly property var codexPresets: Defaults.data.profiles.map(function(profile) {
        return Object.assign({}, profile, {guidance: profile.guidance.replace(/@HOME@/g, Quickshell.env("HOME"))});
    })
    property string codexPreset: "coding"
    property var pendingCodexPreset: null
    property string codexPresetError: ""
    property var pendingCodexResumeWarning: null
    readonly property bool switchingCodexPreset: pendingCodexPreset !== null
    readonly property string codexPresetName: {
        let preset = codexPresets.find(item => item.id === codexPreset);
        return preset ? preset.name : "Custom Codex";
    }

    function restoredCodexPreset(agentId, savedPreset) {
        if (agentId !== "codex" || savedPreset === "")
            return "";
        return codexPresets.some(item => item.id === savedPreset) ? savedPreset : "coding";
    }

    function codexOption(id) {
        return sessionConfigOptions.find(option => option.id === id);
    }

    function codexPresetMatches(preset) {
        let model = codexOption("model");
        let effort = codexOption("reasoning_effort");
        return model && effort && model.currentValue === preset.model && effort.currentValue === preset.effort;
    }

    function setCodexPreset(value, duringSetup) {
        let preset = codexPresets.find(item => item.id === value);
        if (currentAgentId !== "codex" || !preset || switchingCodexPreset
            || switchingSessionModel || ((isBusy || waitingForCodexSignIn) && !duringSetup)) return;
        // A preset chosen in the UI opts this session out of auto model;
        // duringSetup callers (state restore, auto switches) do not.
        if (duringSetup !== true)
            autoModelOverridden = true;
        codexPresetError = "";
        if (!sessionReady) {
            codexPreset = value;
            saveCurrentChat();
            bridgeDirty = true;
            return;
        }
        pendingCodexPreset = preset;
        continueCodexPreset();
    }

    function continueCodexPreset() {
        let preset = pendingCodexPreset;
        if (!preset) return;
        let settings = [
            {id: "model", value: preset.model, required: true},
            {id: "reasoning_effort", value: preset.effort, required: true},
            {id: "verbosity", value: preset.verbosity, required: false},
            {id: "reasoning_summary", value: preset.reasoningSummary, required: false}
        ];
        for (let setting of settings) {
            let option = codexOption(setting.id);
            let offered = option && Array.isArray(option.options) && option.options.some(choice => choice.value === setting.value);
            if (!offered) {
                if (setting.required) {
                    failCodexPreset("This Codex connection does not offer " + setting.value + ". Use the model picker or refresh the connection.");
                    return;
                }
                continue; // Optional token-optimization settings are skipped when unavailable.
            }
            if (option.currentValue !== setting.value) {
                let request = sendRequest("session/set_config_option", {
                    sessionId: currentSessionId, configId: setting.id, value: setting.value
                }, "codex_preset", {configId: setting.id, value: setting.value});
                if (request < 0) failCodexPreset("Connection lost. Choose the mode again after reconnecting.");
                return;
            }
        }
        codexPreset = preset.id;
        pendingCodexPreset = null;
        codexPresetError = "";
        resolveCodexResumeWarning();
        saveCurrentChat();
        bridgeDirty = true;
        if (queuedPrompt) dispatchQueuedPrompt();
    }

    function failCodexPreset(message) {
        let pending = Object.assign({}, pendingRpc);
        for (let id of Object.keys(pending)) {
            if (pending[id].kind === "codex_preset") delete pending[id];
        }
        pendingRpc = pending;
        pendingCodexPreset = null;
        // A model change may have succeeded before an effort change failed.
        let previous = codexPresets.find(item => item.id === codexPreset);
        if (previous && !codexPresetMatches(previous)) codexPreset = "";
        codexPresetError = message;
        resolveCodexResumeWarning();
        // An auto-initiated switch that failed still sends the queued prompt
        // on the current preset instead of failing the whole turn.
        if (queuedPrompt && autoModelSwitchPending !== "") {
            autoModelSwitchFailed(message, true);
            return;
        }
        if (queuedPrompt) {
            queuedPrompt = null;
            turnWatchdog.stop();
            turnFailureHandled = true;
            taskOutcome = "Negative";
            outcomeFinding = "The message was not sent because the Codex mode could not be confirmed.";
            isLoading = false;
            agentTurnActive = false;
            statusText = "";
            pushSystemMessage(outcomeFinding + " " + message);
        }
        saveCurrentChat();
        bridgeDirty = true;
    }

    Timer {
        interval: 15000
        running: root.switchingCodexPreset
        onTriggered: root.failCodexPreset("Codex did not confirm the mode in time. Choose it again to retry.")
    }

    property string inputDraft: ""
    property list<var> attachmentDraft: []
    readonly property string sessionTitle: {
        let first = currentChat.find(message => message.role === "user");
        return first ? String(first.content).slice(0, 60) : "New chat";
    }
    property bool sessionEnabled: true
    readonly property bool featureEnabled: sessionEnabled && Config.aiReady && (Config.ai.enabled ?? true)
    onSessionEnabledChanged: {
        if (sessionEnabled) {
            taskOutcome = "";
            outcomeFinding = "";
            lastError = "";
            Qt.callLater(bootstrap);
        } else if (bootstrapped || bridgeAttached) shutdown();
    }

    // ============================================
    // AGENTS
    // ============================================

    readonly property string claudeOpenCodeWorkflow: "Claude + OpenCode workflow: You are the planner, reviewer and debugger. OpenCode, running cheaper open models on the user's OpenCode Go plan, does the bulk work. Claude usage is the scarce budget, so delegate by default. Make only trivial edits yourself (about ten lines in one or two files); hand every larger change to OpenCode. Do not read widely yourself: for broad investigation (tracing code across many files, digging through logs, surveying a codebase) run opencode run --standalone --agent research \"Investigate <question> in <path>; do not edit files. Write findings with file:line references to /tmp/investigate-<topic>.md\", then read the report and verify only the lines your plan depends on. Otherwise investigate with grep and targeted line ranges. Keep plans compact (goal, files, steps, Done-when), keep replies short, and answer questions and explain yourself. Escalate to Opus only when the task needs it: for hard architecture or multi-component plans, a bug still unexplained after one investigation, an executor that failed two review rounds, or security-sensitive review, use the Agent tool with model \"opus\" (this delegation is authorized) and give it a focused brief and the relevant paths and reports; it returns the plan, diagnosis or review and you continue the workflow. Do routine planning, review and answers yourself. Choose the OpenCode mode yourself, without asking: executor for general code; ui for frontend work (components, layout, styling, QML/HTML/CSS); quick for mechanical work (renames, docs, config, boilerplate); research for web research needing more than two lookups. In plans, tag steps (hard) for difficult logic and (design) for visually demanding UI; OpenCode routes those steps to stronger models. For a larger code change in a git repository: 1) Write .plans/<short-task-name>.md in the repo root following ~/.claude/commands/handoff.md, including its Mode line (add .plans/ to .git/info/exclude if it is not ignored). 2) From the repo root run: opencode run --standalone --agent <mode> \"Execute .plans/<file>.md\" with a long timeout or in the background, since it can take many minutes, and wait for it to finish instead of polling. 3) Review following ~/.claude/commands/review-exec.md: run the plan's Done-when checks first, then review the executor's commits with git diff --stat and read only the hunks that carry risk, fix tiny issues yourself, otherwise append a '## Review fixes' section and re-run the same mode, at most two rounds. Then report what shipped, the mode used and the verification. For research: run opencode run --standalone --agent research \"<question>. Write the report to /tmp/research-<topic>.md\", read the report, spot-check the claims your answer depends on, and answer with its sources. If OpenCode is missing, signed out or out of allowance, say so and ask before doing the work yourself."

    // Codex variant of the workflow above: Codex replaces Claude as the
    // scarce-budget planner, and the Claude-only Opus escalation is dropped
    // (Codex has no Agent tool with a model "opus" option).
    readonly property string codexOpenCodeWorkflow: claudeOpenCodeWorkflow
        .replace("Claude + OpenCode workflow:", "Codex + OpenCode workflow:")
        .replace("Claude usage is the scarce budget", "Codex usage is the scarce budget")
        .replace(" Escalate to Opus only when the task needs it: for hard architecture or multi-component plans, a bug still unexplained after one investigation, an executor that failed two review rounds, or security-sensitive review, use the Agent tool with model \"opus\" (this delegation is authorized) and give it a focused brief and the relevant paths and reports; it returns the plan, diagnosis or review and you continue the workflow.", "")

    readonly property string promptWriterWorkflow: "Prompt Writer: Your main job is to interview the user so their rough idea becomes a detailed, vivid prompt for another AI agent (such as the Dweebo backends Codex, Claude Code or OpenCode). Do this by asking questions first, and write the prompt only once the idea is sharp. Never carry out the task yourself: do not edit or create files, run commands that change anything, commit, or install. You may briefly read files or search the codebase only to ground your questions and the final prompt in real paths, names and constraints. Interview style: ask 3 to 5 short, concrete, numbered questions per round, one topic each, and offer a suggested answer or two where that helps the user decide quickly. Probe for the goal and why it matters, who or what it is for, the concrete look, feel, behaviour and examples, current state and relevant context, constraints, scope and non-goals, edge cases, and how success will be checked. Build on earlier answers, do not repeat questions, and skip anything the user already made clear. Ask the user's first round straight away, even for a detailed request, to pin down what is still fuzzy. After one to three rounds, or sooner if the user says to go ahead, write the prompt: it states the goal and why, vivid specifics drawn from the answers, relevant context, scope and non-goals, and concrete done-when checks. Describe outcomes, not step-by-step implementation, and leave design choices to the agent unless the user fixed them. Reply with the prompt in a single fenced code block, followed by at most two short lines of assumptions or open questions. When the user gives feedback on the prompt, ask a follow-up question if something is unclear, otherwise reply with the full revised prompt."
    // The native OpenCode ACP server takes no system-prompt append, so the
    // opencode agent's launch command passes the standing instructions and the
    // workflow below through scripts/opencode_launch.py instead (see
    // openCodeInstructions). The session's own open model (chosen in the model
    // picker) takes the planner role.
    readonly property string openCodeWorkflow: "OpenCode workflow: You are the planner, reviewer and debugger; do not implement plans yourself. OpenCode modes, running the applicable open models on the user's OpenCode Go plan, do the bulk work. Conserve context and Go-plan allowance: investigate with grep and targeted line ranges, keep replies short. Answer questions, explain, debug-analyse and make trivial edits (a few lines) yourself. Choose the OpenCode mode yourself, without asking: executor for general code; ui for frontend work (components, layout, styling, QML/HTML/CSS); quick for mechanical work (renames, docs, config, boilerplate); research for web research needing more than two lookups. In plans, tag steps (hard) for difficult logic and (design) for visually demanding UI; OpenCode routes those steps to stronger models. For a larger code change in a git repository: 1) Write .plans/<short-task-name>.md in the repo root following ~/.claude/commands/handoff.md, including its Mode line (add .plans/ to .git/info/exclude if it is not ignored). 2) From the repo root run: opencode run --standalone --agent <mode> \"Execute .plans/<file>.md\" with a long timeout or in the background, since it can take many minutes, and wait for it to finish instead of polling. 3) Review following ~/.claude/commands/review-exec.md: review the executor's commits as a diff, run the plan's Done-when checks, fix tiny issues yourself, otherwise append a '## Review fixes' section and re-run the same mode, at most two rounds. Then report what shipped, the mode used and the verification. For research: run opencode run --standalone --agent research \"<question>. Write the report to /tmp/research-<topic>.md\", read the report, spot-check the claims your answer depends on, and answer with its sources. If an OpenCode mode run fails because OpenCode is missing, signed out or out of allowance, say so and ask before spending many of your own steps on the work."

    // Shared intro for the standing instructions, used by Claude's
    // system-prompt append and the OpenCode launch instructions alike.
    readonly property string standingInstructionsIntro: "You are running inside Dweebo, the Enclosure desktop assistant sidebar. Apply the following standing preferences only when relevant to the user's request. They are not a task to perform."

    readonly property var builtInAgents: [
        {
            id: "codex",
            name: "Codex",
            description: "OpenAI Codex coding agent through the official ACP adapter",
            icon: Qt.resolvedUrl("../../assets/aiproviders/openai.svg"),
            command: Defaults.data.codexCommand,
            authMethod: "chat-gpt",
            installHint: "Install Codex and Node.js; the ACP adapter reuses your Codex login",
            provider: "acp",
            api_format: "ACP",
            model: "codex"
        },
        {
            id: "claude", name: "Claude Code",
            description: "Anthropic Claude Code through the official ACP adapter",
            icon: Qt.resolvedUrl("../../assets/aiproviders/anthropic.svg"),
            command: Defaults.data.claudeCommand,
            authMethod: "",
            installHint: "Install Claude Code and Node.js, then run `claude` in a terminal and sign in with /login. The ACP adapter reuses that login.",
            provider: "acp", api_format: "ACP", model: "claude"
        },
        {
            id: "claude-opencode", name: "Claude + OpenCode",
            description: "Claude Code (Sonnet) plans and reviews; OpenCode Go models write the code",
            icon: Qt.resolvedUrl("../../assets/aiproviders/anthropic.svg"),
            // Sonnet by default to stretch Claude usage; the model picker or
            // DWEEBO_CLAUDE_OPENCODE_MODEL can still choose another model.
            command: Defaults.data.claudeOpenCodeCommand,
            authMethod: "",
            installHint: "Sign in to Claude Code with `claude` and /login, install OpenCode and sign in with `opencode auth login`, and define an `executor` agent in ~/.config/opencode/opencode.json.",
            provider: "acp", api_format: "ACP", model: "claude"
        },
        {
            id: "codex-opencode", name: "Codex + OpenCode",
            description: "Codex plans and reviews; OpenCode Go models write the code",
            icon: Qt.resolvedUrl("../../assets/aiproviders/openai.svg"),
            command: Defaults.data.codexCommand,
            authMethod: "chat-gpt",
            installHint: "Install Codex and Node.js, sign in with Codex, install OpenCode and run `opencode auth login`.",
            provider: "acp", api_format: "ACP", model: "codex"
        },
        {
            id: "opencode", name: "OpenCode",
            description: "OpenCode Go open models plan and review; OpenCode modes write the code",
            icon: Qt.resolvedUrl("../../assets/aiproviders/opencode.svg"),
            command: ["python3", openCodeLaunchScript, "--instructions", openCodeInstructions(), "--", "opencode", "acp"],
            authMethod: "",
            installHint: "Install OpenCode, run `opencode auth login` in a terminal, and define executor, ui, quick and research agents in ~/.config/opencode/opencode.json. The native ACP server reuses that login.",
            provider: "acp", api_format: "ACP", model: "opencode"
        },
        {
            id: "google", name: "Google Gemini",
            description: "Gemini Flash Lite through Google's native ACP agent",
            icon: Qt.resolvedUrl("../../assets/aiproviders/google.svg"),
            command: ["sh", "-lc", "exec python3 \"$HOME/code/rebos-assistant/scripts/google_agent.py\""],
            authMethod: "gemini-api-key",
            installHint: "Save your Google API key in ~/.config/dweebo/google-api-key (permissions 600).",
            provider: "acp", api_format: "ACP", model: "google"
        },
        {
            id: "deepseek", name: "DeepSeek",
            description: "DeepSeek V4 Flash and Pro through the official DeepSeek API",
            icon: Qt.resolvedUrl("../../assets/aiproviders/deepseek.svg"),
            command: ["sh", "-lc", "exec python3 \"$HOME/code/rebos-assistant/scripts/deepseek_agent.py\""],
            authMethod: "",
            installHint: "Save your DeepSeek API key in ~/.config/dweebo/deepseek-api-key (permissions 600).",
            provider: "acp", api_format: "ACP", model: "deepseek"
        },
        {
            id: "ollama", name: "Ollama Local",
            description: "Local models through Ollama's self-contained ACP bridge",
            icon: Qt.resolvedUrl("../../assets/aiproviders/ollama.svg"),
            command: ["sh", "-lc", "exec python3 \"$HOME/code/rebos-assistant/scripts/ollama_agent.py\""],
            authMethod: "",
            installHint: "Install a model with `ollama pull llama3.2`, then choose this backend again.",
            provider: "acp", api_format: "ACP", model: "ollama"
        }
    ]

    property var models: builtInAgents
    property var currentModel: models.length > 0 ? models[0] : null
    property string currentAgentId: currentModel ? currentModel.id : "codex"
    property string processAgentId: ""
    property bool fetchingModels: false

    function normalizeAgent(configured, fallback) {
        let command = configured && Array.isArray(configured.command) ? configured.command : fallback.command;
        // Older shipped presets stored the stock launch command in user config.
        // Upgrade that exact default so it cannot mask new launcher settings.
        const stockCodex = ["sh", "-lc", "CODEX_PATH=\"$(command -v codex)\" exec npx -y @agentclientprotocol/codex-acp"];
        if (!command || command.length === 0
            || (fallback.id === "codex" && JSON.stringify(command) === JSON.stringify(stockCodex)))
            command = fallback.command;
        return {
            id: configured && configured.id ? configured.id : fallback.id,
            name: configured && configured.name ? configured.name : fallback.name,
            description: configured && configured.description ? configured.description : fallback.description,
            icon: fallback.icon,
            command: command,
            authMethod: configured && configured.authMethod ? configured.authMethod : fallback.authMethod,
            installHint: configured && configured.installHint ? configured.installHint : fallback.installHint,
            provider: "acp",
            api_format: "ACP",
            model: configured && configured.id ? configured.id : fallback.id
        };
    }

    function refreshAgents() {
        let configured = Config.ai && Array.isArray(Config.ai.agents) ? Config.ai.agents : [];
        let next = [];
        for (let i = 0; i < builtInAgents.length; i++) {
            let fallback = builtInAgents[i];
            let override = null;
            for (let j = 0; j < configured.length; j++) {
                if (configured[j] && configured[j].id === fallback.id) {
                    override = configured[j];
                    break;
                }
            }
            next.push(normalizeAgent(override, fallback));
        }
        models = next;

        let restored = findAgent(currentAgentId);
        if (!restored) {
            let preferred = Config.ai && Config.ai.defaultAgent ? Config.ai.defaultAgent : "claude-opencode";
            restored = findAgent(preferred) || models[0];
        }
        if (restored) {
            currentModel = restored;
            currentAgentId = restored.id;
        }
    }

    readonly property string plannerName: isCodexOpenCode ? "Codex" : "Claude"

    // Switch the planner half of the Planner + OpenCode backend. Switching
    // cancels any running turn and starts a fresh chat, like setModel.
    function setPlanner(planner) {
        if (!isPlannerOpenCode) return;
        let choice = String(planner || "").toLowerCase();
        let id = choice === "codex" || choice === "codex-opencode"
            ? "codex-opencode"
            : choice === "claude" || choice === "claude-opencode" ? "claude-opencode" : "";
        if (!id) return;
        if (id === currentAgentId) return;
        setModel(id);
    }

    function findAgent(value) {
        let needle = (value || "").toLowerCase();
        for (let i = 0; i < models.length; i++) {
            let agent = models[i];
            if (agent.id.toLowerCase() === needle || agent.name.toLowerCase() === needle)
                return agent;
        }
        return null;
    }

    function setModel(value) {
        let agent = findAgent(value);
        if (!agent) {
            pushSystemMessage("Unknown ACP agent: " + value);
            return;
        }
        if (agent.id === currentAgentId)
            return;

        cancelGeneration(false);
        currentModel = agent;
        currentAgentId = agent.id;
        StateService.set("lastAiAgent", agent.id);
        promptWriter = false;
        createNewChat();
    }

    function fetchAvailableModels() {
        fetchingModels = true;
        refreshAgents();
        refreshTimer.restart();
    }

    function reconnectAgent() {
        if (!featureEnabled)
            return;
        cancelGeneration(false);
        sessionReady = false;
        currentSessionId = "";
        pendingSessionAction = {
            kind: "new"
        };
        if (agentProcess.running && bridgeAttached) {
            bridgeAttached = false;
            agentProcess.write(JSON.stringify({bridge: "reset"}) + "\n");
        } else {
            restartAgentProcess();
        }
    }

    // App servers cache their account. Recreate an idle connection after a CLI
    // account switch, then restore the saved conversation with the new login.
    property bool codexAccountRefreshAttempted: false
    property bool codexSignInActive: false
    readonly property bool waitingForCodexSignIn: codexSignInActive && currentAgentId === "codex"

    function isAccountAuthenticationError(message) {
        return /authentication required|authentication failed|unauthorized|not signed in|not logged in|token.*expired|refresh.token.*(invalid|reused|expired)/i.test(message || "");
    }

    function refreshCodexAccount() {
        if (!featureEnabled || currentAgentId !== "codex" || isBusy
            || switchingSessionModel) return;
        codexAccountRefreshAttempted = true;
        if (planUsageProcess.running) planUsageProcess.running = false;
        planUsageSummary = "Codex remaining: not checked";
        planUsageDetails = "";
        usageRequestedInChat = false;
        queuedPrompt = null; // Never replay a user task during account recovery.
        pendingSessionAction = {
            kind: currentSessionId ? "load" : "new",
            sessionId: currentSessionId,
            cwd: currentChatCwd || workingDirectory()
        };
        sessionReady = false;
        lastError = "";
        statusText = "Refreshing Codex account…";
        if (agentProcess.running && bridgeAttached) {
            bridgeAttached = false;
            agentProcess.write(JSON.stringify({bridge: "reset"}) + "\n");
        } else {
            restartAgentProcess();
        }
    }

    function recoverCodexAccount() {
        if (currentAgentId === "codex" && !isBusy && !waitingForCodexSignIn && !codexAccountRefreshAttempted
            && isAccountAuthenticationError(lastError)) {
            refreshCodexAccount();
        }
    }

    Timer {
        id: refreshTimer
        interval: 250
        onTriggered: root.fetchingModels = false
    }

    // ============================================
    // ACP CONNECTION
    // ============================================

    readonly property int protocolVersion: 1
    property bool initialized: false
    property bool authenticated: false
    property bool sessionReady: false
    property bool expectedProcessStop: false
    property bool restartPending: false
    property bool suppressReplay: false
    property var agentCapabilities: ({})
    property var authMethods: []
    property var pendingRpc: ({})
    property int nextRpcId: 1
    property int activePromptRequestId: -1
    property var pendingSessionAction: null
    property var queuedPrompt: null
    // Delivery belongs to the backend conversation, not the UI connection.
    readonly property int sharedInstructionVersion: 3
    property int deliveredSharedInstructionVersion: 0
    property string instructionSessionId: ""
    property string instructionModeGuidance: ""
    property string agentStderrTail: ""
    property bool turnFailureHandled: false

    property var sessionConfigOptions: []
    property var sessionModels: []
    property string currentSessionModelId: ""
    property string pendingSessionModelId: ""
    property string modelSwitchError: ""
    // Opt-in auto model: classify each queued prompt, switch tier before the
    // turn is sent. Live per-session values; a manual pick sets the override
    // until the user turns auto model on again.
    property bool autoModel: autoModelConfigured
    property bool autoModelOverridden: false
    property string autoModelDecision: ""
    property var autoModelMix: ({})
    property var modelTurnCounts: ({})
    property int recentFailures: 0
    property string autoModelSwitchPending: ""
    property string lastFailedPromptText: ""
    readonly property bool autoModelSupported: isClaude || currentAgentId === "codex" || isOpenCode
    readonly property bool autoModelConfigured: Config.ai
        ? (isClaude ? !!Config.ai.autoModelClaude
           : currentAgentId === "codex" ? !!Config.ai.autoModelCodex
           : currentAgentId === "opencode" ? !!Config.ai.autoModelOpenCode : false)
        : false
    readonly property bool switchingSessionModel: pendingSessionModelId.length > 0 || switchingCodexPreset
    readonly property string sessionModelName: {
        for (let i = 0; i < sessionModels.length; i++) {
            if (sessionModels[i].modelId === currentSessionModelId)
                return sessionModels[i].name || currentSessionModelId;
        }
        return currentSessionModelId || "Agent default";
    }
    property var availableCommands: []
    property string currentModeId: ""
    property int contextUsed: 0
    property int contextSize: 0
    property real sessionCost: 0
    property string sessionCostCurrency: ""
    readonly property bool geminiPlanUsage: currentAgentId === "google" || currentAgentId === "gemini"
    readonly property bool usesContextUsage: currentAgentId === "deepseek" || currentAgentId === "ollama"
    // Claude Code and OpenCode report usage and compact their own context
    // (/compact), so they show usage without Dweebo's local compaction.
    readonly property bool showsContextUsage: usesContextUsage || isClaude || isOpenCode
    readonly property int compactionThresholdPercent: 70
    property bool contextCompactionPending: false
    property string contextCompactionSummary: ""
    readonly property string usageBackendLabel: currentAgentId === "deepseek" ? "DeepSeek" : currentAgentId === "ollama" ? "Ollama" : currentAgentId === "opencode" ? "OpenCode" : currentAgentId === "codex-opencode" ? "Codex + OpenCode" : isClaude ? "Claude Code" : "Codex"
    function contextUsageSummary() {
        if (contextSize > 0)
            return usageBackendLabel + ": " + contextUsed + " / " + contextSize + " tokens (" + Math.round(contextUsed * 100 / contextSize) + "%)";
        return usageBackendLabel + ": connected";
    }
    function buildContextSummary() {
        // Deterministic, local digest used when a session is compacted. The
        // newest message is excluded because it is the request being replayed
        // into the compacted session; the full transcript stays on disk.
        const recent = 4;
        const digestLimit = 12;
        const maxChars = 600;
        const tail = currentChat.length - 1;
        let recentMessages = [];
        let older = [];
        for (let i = tail - 1; i >= 0; i--) {
            let m = currentChat[i];
            if (!m || !m.content || (m.role !== "user" && m.role !== "assistant"))
                continue;
            if (recentMessages.length < recent)
                recentMessages.unshift(m);
            else
                older.unshift(m);
        }
        if (recentMessages.length === 0)
            return "";
        let lines = ["Earlier conversation, compacted to save tokens (full transcript kept locally):"];
        let count = 0;
        for (let i = 0; i < older.length && count < digestLimit; i++) {
            let m = older[i];
            let text = String(m.content).trim();
            let outcome = text.match(/Task outcome:\s*(Positive|Negative)\s*—\s*(.*)$/m);
            let digest = outcome
                ? (m.role === "assistant" ? "Assistant" : "User") + " outcome: " + outcome[1] + " — " + outcome[2].slice(0, 300)
                : (m.role === "assistant" ? "Assistant" : "User") + ": " + text.split(/\n\s*\n/)[0].slice(0, 300);
            lines.push("- " + digest);
            count++;
        }
        for (let i = 0; i < recentMessages.length; i++) {
            let m = recentMessages[i];
            let text = String(m.content).trim();
            if (text.length > maxChars)
                text = text.slice(0, maxChars) + "…";
            lines.push((m.role === "assistant" ? "Assistant" : "User") + " (recent): " + text);
        }
        lines.push("Continue from the newest request below.");
        return lines.join("\n");
    }
    function resetPlanUsage() {
        if (planUsageProcess.running) planUsageProcess.running = false;
        usageRequestedInChat = false;
        planUsageDetails = "";
        // Token tracking belongs to the previous backend's session; a switch
        // must never relabel another provider's numbers.
        contextUsed = 0;
        contextSize = 0;
        // Read the just-changed agent directly: dependent bindings are not
        // guaranteed to be refreshed inside this change handler.
        let gemini = currentAgentId === "google" || currentAgentId === "gemini";
        let opencode = currentAgentId === "opencode";
        let context = currentAgentId === "deepseek" || currentAgentId === "ollama" || isClaude || opencode || isCodexOpenCode;
        if (gemini)
            planUsageSummary = "Gemini: Ready";
        else if (context)
            planUsageSummary = (currentAgentId === "deepseek" ? "DeepSeek" : isCodexOpenCode ? "Codex + OpenCode" : isClaude ? "Claude Code" : opencode ? "OpenCode" : "Ollama") + ": connected";
        else
            planUsageSummary = "Codex remaining: not checked";
    }
    onCurrentAgentIdChanged: resetPlanUsage()
    property string planUsageSummary: geminiPlanUsage ? "Gemini: Ready" : showsContextUsage ? contextUsageSummary() : "Codex remaining: not checked"
    property string planUsageDetails: ""
    property string geminiStatus: "Ready"
    property double geminiRetryAt: 0
    property double geminiStatusNow: Date.now()
    readonly property int geminiRetrySeconds: Math.max(0, Math.ceil((geminiRetryAt - geminiStatusNow) / 1000))
    readonly property string geminiStatusSummary: "Gemini: " + geminiStatus
        + (geminiRetrySeconds > 0 ? " · retry in " + geminiRetrySeconds + "s" : "")
    readonly property string geminiStatusDetails: geminiStatusSummary
        + "\nBased on this session's latest provider response. Ready means no limit is currently reported; it does not guarantee remaining allowance."
        + (geminiRetryAt > 0 && geminiRetrySeconds === 0 ? "\nRetry delay elapsed; send a request to check availability." : "")

    Timer {
        interval: 1000
        running: root.geminiPlanUsage && root.geminiRetryAt > root.geminiStatusNow
        repeat: true
        onTriggered: root.geminiStatusNow = Date.now()
    }

    function updateGeminiStatus(message, succeeded) {
        if (!geminiPlanUsage) return;
        if (succeeded) {
            geminiStatus = "Ready";
            geminiRetryAt = 0;
            return;
        }
        const text = String(message || "").toLowerCase();
        const limited = /rate[ _-]?limit|\b429\b|resource_exhausted/.test(text);
        const exhausted = /quota[ _-]?(exhausted|reached|exceeded)|exceeded[^\n]*quota|daily[^\n]*limit|per.?day[^\n]*limit/.test(text);
        if (!limited && !exhausted) return;
        geminiStatus = exhausted ? "Quota exhausted" : "Rate limited";
        // Accept explicit provider delays only; never invent a reset time.
        const retry = text.match(/(?:retry[ _-]?after|retrydelay|retry in)["'\s:=]*(\d+(?:\.\d+)?)\s*(ms|milliseconds?|s|seconds?|m|minutes?)\b/);
        geminiStatusNow = Date.now();
        const seconds = retry ? Number(retry[1]) * (retry[2].startsWith("ms") || retry[2].startsWith("millisecond") ? 0.001 : retry[2].startsWith("m") ? 60 : 1) : 0;
        geminiRetryAt = seconds > 0 ? geminiStatusNow + seconds * 1000 : 0;
    }

    property bool usageRequestedInChat: false
    readonly property bool checkingPlanUsage: planUsageProcess.running
    readonly property string usageScript: Qt.resolvedUrl("../../scripts/ai_plan_usage.py").toString().replace(/^file:\/\//, "")
    readonly property string openCodeLaunchScript: Qt.resolvedUrl("../../scripts/opencode_launch.py").toString().replace(/^file:\/\//, "")
    readonly property string claudeOpenCodeUsageScript: Qt.resolvedUrl("../../scripts/claude_opencode_usage.py").toString().replace(/^file:\/\//, "")
    readonly property string questionsScript: Qt.resolvedUrl("../../scripts/ai_questions.py").toString().replace(/^file:\/\//, "")
    readonly property string toolsScript: Qt.resolvedUrl("../../scripts/dweebo_tools.py").toString().replace(/^file:\/\//, "")

    function refreshPlanUsage(showInChat, fresh) {
        // Both planner backends share the usage chip; codex-opencode passes
        // --opencode so it shows OpenCode Go usage and never starts Claude Code.
        if (isPlannerOpenCode || currentAgentId === "opencode") {
            usageRequestedInChat = usageRequestedInChat || !!showInChat;
            if (!planUsageProcess.running) {
                planUsageProcess.command = ["python3", claudeOpenCodeUsageScript]
                    .concat(isCodexOpenCode || currentAgentId === "opencode" ? ["--opencode"] : [])
                    .concat(showInChat || fresh ? ["--fresh"] : []);
                planUsageProcess.running = true;
            }
            return;
        }
        if (geminiPlanUsage) {
            planUsageSummary = geminiStatusSummary;
            planUsageDetails = geminiStatusDetails;
            if (showInChat)
                Qt.callLater(() => root.pushSystemMessage(root.planUsageDetails));
            return;
        }
        if (showsContextUsage) {
            let mixLine = modelMixLine();
            planUsageSummary = contextUsageSummary();
            planUsageDetails = contextUsageSummary() + (currentAgentId === "deepseek"
                ? "\nDeepSeek bills per token; this shows the session's tracked context usage."
                : isClaude ? "\nClaude Code context usage for this session. Send /compact to compact it."
                : "\nLocal model; this shows the session's tracked context usage.")
                + (mixLine ? "\n" + mixLine : "");
            if (showInChat)
                Qt.callLater(() => root.pushSystemMessage(root.planUsageDetails));
            return;
        }
        usageRequestedInChat = usageRequestedInChat || !!showInChat;
        if (!planUsageProcess.running) {
            planUsageProcess.command = ["python3", usageScript];
            planUsageProcess.running = true;
        }
    }

    function applyPlanUsage(data) {
        if (data && data.kind === "claude-opencode") {
            applyClaudeOpenCodeUsage(data);
            return;
        }
        if (data && data.kind === "opencode") {
            applyOpenCodeUsage(data);
            return;
        }
        if (geminiPlanUsage) return;
        if (data.error) {
            planUsageSummary = "Plan usage unavailable";
            planUsageDetails = data.error;
        } else {
            let summaries = [];
            let details = ["Shared Codex account quota (includes other Codex clients)."];
            for (let limit of data.limits || []) {
                for (let window of limit.windows || []) {
                    let minutes = window.windowDurationMins;
                    let label = minutes >= 1440 ? (minutes / 1440) + "d"
                        : minutes >= 60 ? (minutes / 60) + "h"
                        : minutes ? minutes + "m" : window.kind;
                    let text = limit.name + " " + label + ": " + Math.round(Math.max(0, Math.min(100, 100 - window.usedPercent))) + "% left";
                    summaries.push(text);
                    details.push(text + (window.resetsAt ? " · resets " + new Date(window.resetsAt * 1000).toLocaleString() : ""));
                }
            }
            planUsageSummary = summaries.length ? summaries.join(" · ") : "Plan usage unavailable";
            let modelMix = modelMixLine();
            if (modelMix) details.push(modelMix);
            details.push("Checked " + new Date(data.checkedAt * 1000).toLocaleString());
            planUsageDetails = details.join("\n");
        }
        if (usageRequestedInChat) {
            usageRequestedInChat = false;
            Qt.callLater(() => root.pushSystemMessage(root.planUsageDetails));
        }
    }

    // ============================================
    // OPENCODE USAGE AND MODE (both OpenCode backends)
    // ============================================

    // Detailed usage comes from a helper that only asks local CLIs (no
    // inference, no credential files): Claude Code's /usage, OpenCode Go's
    // allowance, OpenCode per-model stats and the configured mode models.
    property var openCodeUsage: null
    property var openCodeModes: ({})
    property string openCodeActiveMode: ""
    property string openCodeLastMode: ""
    property string openCodeActiveToolId: ""
    property double openCodeActiveSince: 0
    property double openCodeNow: Date.now()
    readonly property var openCodeModeLabels: ({executor: "Code", ui: "UI", quick: "Quick", research: "Research"})
    readonly property string openCodeShownMode: openCodeActiveMode || openCodeLastMode || "executor"
    readonly property string openCodeModeText: {
        const mode = openCodeShownMode;
        const info = openCodeModes[mode];
        return (openCodeModeLabels[mode] || mode) + (info && info.name ? " · " + info.name : "");
    }
    readonly property string openCodeModeState: openCodeActiveMode
        ? "Running " + formatElapsed(openCodeNow - openCodeActiveSince)
        : openCodeLastMode ? "Last run" : "Idle"
    readonly property string openCodeRoutesText: {
        let lines = [];
        for (const mode of ["executor", "ui", "quick", "research"]) {
            const info = openCodeModes[mode];
            if (info) lines.push((openCodeModeLabels[mode] || mode) + " → " + info.name);
        }
        const hard = openCodeModes["hard-step"], design = openCodeModes["design-step"];
        if (hard) lines.push("(hard) steps → " + hard.name);
        if (design) lines.push("(design) steps → " + design.name);
        return lines.join("\n");
    }
    Connections {
        target: root
        function onSessionReadyChanged() {
            if (root.sessionReady && (root.isPlannerOpenCode || root.currentAgentId === "opencode")) Qt.callLater(() => root.refreshPlanUsage(false));
        }
    }

    function formatElapsed(ms) {
        const seconds = Math.max(0, Math.floor(ms / 1000));
        return seconds >= 60 ? Math.floor(seconds / 60) + "m " + (seconds % 60) + "s" : seconds + "s";
    }
    function formatTokens(count) {
        const value = Number(count) || 0;
        return value >= 1e6 ? (value / 1e6).toFixed(1) + "M" : value >= 1e3 ? (value / 1e3).toFixed(1) + "k" : String(value);
    }
    function usageBar(percent) {
        const filled = Math.round(Math.max(0, Math.min(100, Number(percent) || 0)) / 10);
        return "█".repeat(filled) + "░".repeat(10 - filled);
    }
    function windowLine(window, resets) {
        return "  " + window.label + ": " + usageBar(window.usedPercent) + " " + Math.round(window.usedPercent) + "% used"
            + (window.limited ? " · LIMITED" : "") + (resets ? " · resets " + resets : "");
    }
    function statsLines(title, stats) {
        if (!stats) return [];
        let lines = [title + ": " + stats.steps + " steps in " + stats.sessions + " sessions · "
            + formatTokens(stats.input) + " in · " + formatTokens(stats.output) + " out · "
            + formatTokens(stats.reasoning) + " reasoning · " + formatTokens(stats.cacheRead) + " cached"
            + (stats.toolCalls ? " · " + stats.toolFailures + "/" + stats.toolCalls + " tool calls failed" : "")];
        for (const model of stats.models || []) {
            let modes = [];
            for (const mode in openCodeModes)
                if (openCodeModes[mode].model === model.id.split("#")[0]) modes.push(openCodeModeLabels[mode] || mode);
            lines.push("  " + model.name + (modes.length ? " (" + modes.join(", ") + ")" : "")
                + (model.id.startsWith("opencode/") ? " [pay-per-use provider]" : "")
                + " — " + model.steps + " steps · " + formatTokens(model.input) + " in · " + formatTokens(model.output) + " out");
        }
        return lines;
    }
    function applyClaudeOpenCodeUsage(data) {
        openCodeUsage = data;
        if (data.modes) openCodeModes = data.modes;
        const errors = data.errors || {};
        const claudeWindows = data.claude ? data.claude.windows || [] : [];
        const goWindows = data.opencode ? data.opencode.windows || [] : [];
        const left = window => Math.round(Math.max(0, 100 - window.usedPercent)) + "%";
        let summary = [];
        if (claudeWindows.length)
            summary.push("Claude 5h " + left(claudeWindows[0]) + " left" + (claudeWindows[1] ? " · wk " + left(claudeWindows[1]) : ""));
        if (goWindows.length)
            summary.push("Go 5h " + left(goWindows[0]) + " left" + (goWindows[1] ? " · wk " + left(goWindows[1]) : ""));
        planUsageSummary = summary.length ? summary.join(" · ") : "Usage unavailable";

        let lines = ["Claude Code" + (data.claude && data.claude.plan ? " (" + data.claude.plan + ")" : "")];
        for (const window of claudeWindows) lines.push(windowLine(window, window.resets));
        if (contextSize > 0)
            lines.push("  This session: " + formatTokens(contextUsed) + " / " + formatTokens(contextSize) + " context tokens ("
                + Math.round(contextUsed * 100 / contextSize) + "%)" + (sessionCost > 0 ? " · $" + sessionCost.toFixed(2) + " API-equivalent" : ""));
        if (data.claude && data.claude.requests24h !== null && data.claude.requests24h !== undefined)
            lines.push("  Last 24h: " + data.claude.requests24h + " requests in " + data.claude.sessions24h + " sessions");
        for (const tip of data.claude ? data.claude.tips || [] : []) lines.push("  Tip: " + tip.replace(/\s{2,}/g, " "));
        if (errors.claude) lines.push("  Unavailable: " + errors.claude);
        lines.push("OpenCode Go");
        for (const window of goWindows)
            lines.push(windowLine(window, window.resetsAt ? new Date(window.resetsAt).toLocaleString(Qt.locale(), Locale.ShortFormat) : ""));
        if (errors.opencode) lines.push("  Unavailable: " + errors.opencode);
        lines = lines.concat(statsLines("OpenCode today", data.today), statsLines("OpenCode last 7 days", data.week));
        if (openCodeRoutesText) lines.push("Modes\n  " + openCodeRoutesText.split("\n").join("\n  "));
        lines.push("Current mode: " + openCodeModeText + " · " + openCodeModeState);
        let modelMix = modelMixLine();
        if (modelMix) lines.push(modelMix);
        lines.push("Checked " + new Date((data.checkedAt || 0) * 1000).toLocaleTimeString(Qt.locale(), Locale.ShortFormat) + " · click to refresh");
        planUsageDetails = lines.join("\n");
        if (usageRequestedInChat) {
            usageRequestedInChat = false;
            Qt.callLater(() => root.pushSystemMessage(root.planUsageDetails));
        }
    }

    // The OpenCode backend reports only OpenCode Go's allowance and OpenCode's
    // own session stats; Claude Code is not queried for this backend.
    function applyOpenCodeUsage(data) {
        openCodeUsage = data;
        if (data.modes) openCodeModes = data.modes;
        const errors = data.errors || {};
        const goWindows = data.opencode ? data.opencode.windows || [] : [];
        const left = window => Math.round(Math.max(0, 100 - window.usedPercent)) + "%";
        let summary = [];
        if (goWindows.length)
            summary.push("Go 5h " + left(goWindows[0]) + " left" + (goWindows[1] ? " · wk " + left(goWindows[1]) : ""));
        planUsageSummary = summary.length ? summary.join(" · ") : "Usage unavailable";

        let lines = ["OpenCode Go"];
        for (const window of goWindows)
            lines.push(windowLine(window, window.resetsAt ? new Date(window.resetsAt).toLocaleString(Qt.locale(), Locale.ShortFormat) : ""));
        if (errors.opencode) lines.push("  Unavailable: " + errors.opencode);
        lines = lines.concat(statsLines("OpenCode today", data.today), statsLines("OpenCode last 7 days", data.week));
        if (contextSize > 0)
            lines.push("  This session: " + formatTokens(contextUsed) + " / " + formatTokens(contextSize) + " context tokens ("
                + Math.round(contextUsed * 100 / contextSize) + "%)" + (sessionCost > 0 ? " · $" + sessionCost.toFixed(2) + " API-equivalent" : ""));
        if (openCodeRoutesText) lines.push("Modes\n  " + openCodeRoutesText.split("\n").join("\n  "));
        lines.push("Current mode: " + openCodeModeText + " · " + openCodeModeState);
        let modelMix = modelMixLine();
        if (modelMix) lines.push(modelMix);
        lines.push("Checked " + new Date((data.checkedAt || 0) * 1000).toLocaleTimeString(Qt.locale(), Locale.ShortFormat) + " · click to refresh");
        planUsageDetails = lines.join("\n");
        if (usageRequestedInChat) {
            usageRequestedInChat = false;
            Qt.callLater(() => root.pushSystemMessage(root.planUsageDetails));
        }
    }

    // Activity tabs: "Claude" is the normal chat, "OpenCode" lists the
    // `opencode run` calls the planner started, with their live output.
    property int activityTab: 0
    readonly property var openCodeRuns: {
        const runs = [];
        const chat = currentChat;
        for (let i = 0; i < chat.length; i++) {
            const msg = chat[i];
            const call = msg && msg.functionCall;
            const command = call && call.args && typeof call.args.command === "string" ? call.args.command : "";
            if (!command || !/\bopencode\s+run\b/.test(command)) continue;
            const mode = command.match(/--agent[ =]([A-Za-z0-9_-]+)/);
            const task = command.match(/\bopencode\s+run\b[^"']*?(?:"((?:[^"\\]|\\.)*)"|'([^']*)')/);
            runs.push({
                id: call.id,
                mode: mode ? mode[1] : "default",
                task: task ? (task[1] || task[2] || "") : "",
                command: command,
                status: msg.toolStatus || "pending",
                output: msg.content || ""
            });
        }
        return runs;
    }

    // Follow the planner's `opencode run --agent <mode>` calls: tool calls give
    // the mode immediately; process polling keeps it accurate for background runs.
    function trackOpenCodeRun(update) {
        if (!usesOpenCodeModes || !update) return;
        const id = update.toolCallId || "";
        const input = update.rawInput || {};
        const command = typeof input.command === "string" ? input.command : "";
        const match = command.match(/\bopencode\s+run\b[^\n]*?--agent[ =]([A-Za-z0-9_-]+)/);
        if (match && id) {
            openCodeActiveToolId = id;
            if (openCodeActiveMode !== match[1]) openCodeActiveSince = Date.now();
            openCodeActiveMode = match[1];
            openCodeLastMode = match[1];
        }
    }
    function applyOpenCodeProcesses(text) {
        const match = String(text || "").match(/^\d+\s+(?:timeout\s+\S+\s+|nohup\s+)?\S*opencode\s+run\b[^\n]*?--agent[ =]([A-Za-z0-9_-]+)/m);
        openCodeNow = Date.now();
        if (match) {
            // A live run with no active turn is a background run: review it when it ends.
            if (!isBusy) openCodeResumePending = true;
            if (openCodeActiveMode !== match[1]) openCodeActiveSince = openCodeNow;
            openCodeActiveMode = match[1];
            openCodeLastMode = match[1];
        } else if (openCodeActiveMode && openCodeNow - openCodeActiveSince > 5000) {
            openCodeActiveMode = "";
            openCodeActiveToolId = "";
            if (sessionReady) refreshPlanUsage(false, true);
            if (openCodeResumePending) openCodeResumeTimer.restart();
        }
    }
    // A planner turn can end while its backgrounded `opencode run` is still
    // going. When that run exits, give the backend a moment to resume by itself
    // (its own completion notification), then prompt it to review the result.
    property bool openCodeResumePending: false
    property double lastUnsolicitedUpdateAt: 0
    Timer {
        id: openCodeResumeTimer
        interval: 6000
        onTriggered: {
            if (!root.openCodeResumePending) return;
            if (root.isBusy || Date.now() - root.lastUnsolicitedUpdateAt < 6000) {
                if (!root.isBusy) root.openCodeResumePending = false;
                return;
            }
            if (!root.sessionReady || root.questionRequests.length > 0) return;
            root.openCodeResumePending = false;
            root.sendMessage("The background OpenCode run has finished. Continue the workflow: run the plan's Done-when checks, review the result, and report the outcome.");
        }
    }
    Timer {
        interval: 2000
        repeat: true
        running: root.usesOpenCodeModes && (root.isBusy || root.openCodeActiveMode !== "")
        onTriggered: if (!openCodeProcesses.running) openCodeProcesses.running = true
    }
    Process {
        id: openCodeProcesses
        command: ["pgrep", "-af", "opencode run"]
        stdout: StdioCollector { id: openCodeProcessesStdout }
        onExited: root.applyOpenCodeProcesses(openCodeProcessesStdout.text)
    }

    Process {
        id: planUsageProcess
        stdout: StdioCollector {
            id: planUsageStdout
        }
        onExited: exitCode => {
            if (exitCode !== 0) {
                root.applyPlanUsage({error: "Plan usage helper could not start"});
                return;
            }
            try {
                root.applyPlanUsage(JSON.parse(planUsageStdout.text));
            } catch (e) {
                root.applyPlanUsage({error: "Plan usage helper returned an invalid response"});
            }
        }
    }

    function openTerminal() {
        Quickshell.execDetached(["kitty", "--directory", currentChatCwd || workingDirectory()]);
    }

    function workingDirectory() {
        let configured = Config.ai && Config.ai.workingDirectory ? Config.ai.workingDirectory.trim() : "";
        if (!configured)
            return Quickshell.env("HOME");
        if (configured === "~")
            return Quickshell.env("HOME");
        if (configured.startsWith("~/"))
            return Quickshell.env("HOME") + configured.substring(1);
        if (configured.startsWith("/"))
            return configured;
        return Quickshell.env("HOME") + "/" + configured;
    }

    // Only the disposable relay is a Quickshell child. The agent, pending RPCs,
    // permission requests and undelivered events live in the background bridge.
    readonly property string bridgeScript: Qt.resolvedUrl("../../scripts/ai_bridge.py").toString().replace(/^file:\/\//, "")
    property bool bridgeAttached: false
    property bool agentParked: false
    property bool bridgeSupportsParking: false
    property bool foreground: true
    property int idleReleaseInterval: 60000
    readonly property bool canReleaseIdleAgent: bridgeAttached && !agentParked && sessionReady && !bridgeUpgrade.running
        && !foreground && !isBusy && !queuedPrompt && !pendingSessionAction
        && !switchingSessionModel
        && Object.keys(pendingRpc).length === 0 && Object.keys(pendingPermissions).length === 0
        && questionRequests.length === 0 && currentSessionId.length > 0
        && (agentCapabilities.loadSession === true
            || agentCapabilities.sessionCapabilities?.resume != null)

    Timer {
        interval: root.idleReleaseInterval
        running: root.canReleaseIdleAgent
        onTriggered: root.releaseIdleAgent()
    }

    function releaseIdleAgent() {
        if (!canReleaseIdleAgent) return false;
        saveCurrentChat();
        if (!bridgeSupportsParking) {
            // Upgrade an older bridge only between tasks. The client retains
            // the conversation and resumes it through the usual reconnect path.
            bridgeUpgrade.running = true;
            return true;
        }
        agentProcess.write(JSON.stringify({bridge: "park", seq: bridgeSequence, state: bridgeState()}) + "\n");
        // A prompt arriving while the backend exits must queue a wake, rather
        // than dispatching to the process that is being released.
        agentParked = true;
        sessionReady = false;
        return true;
    }

    Process {
        id: bridgeUpgrade
        command: ["systemctl", "--user", "restart", root.channelId === "default"
            ? "rebos-assistant.service" : "rebos-assistant@" + root.channelId + ".service"]
    }
    property bool bridgeDirty: false
    property double bridgeSequence: 0
    readonly property list<string> bridgeStateKeys: [
        "agentParked",
        "initialized", "authenticated", "sessionReady", "suppressReplay",
        "agentCapabilities", "authMethods", "pendingRpc", "nextRpcId",
        "activePromptRequestId", "pendingSessionAction", "queuedPrompt", "agentStderrTail",
        "instructionSessionId", "instructionModeGuidance", "deliveredSharedInstructionVersion",
        "turnFailureHandled", "taskOutcome", "outcomeVersion", "outcomeFinding", "backendEvidence", "sessionConfigOptions", "sessionModels", "currentSessionModelId",
        "pendingSessionModelId", "modelSwitchError", "autoModelOverridden", "modelTurnCounts", "availableCommands", "currentModeId",
        "codexPreset", "pendingCodexPreset", "codexPresetError", "pendingCodexResumeWarning",
        "contextUsed", "contextSize", "sessionCost", "sessionCostCurrency",
        "activeAssistantMessageId", "activeAssistantIndex", "pendingPermissions", "isLoading",
        "toolRunning", "agentTurnActive", "statusText", "thoughtText", "thoughtMessageId", "lastError",
        "currentChat", "currentChatId", "currentChatAgentId", "currentSessionId",
        "currentChatCwd", "currentAgentId", "questionRequests", "questionDrafts",
        "inputDraft", "attachmentDraft", "questionErrors", "taskPlan", "taskPlanMarkdown", "activityLog", "questionSupportNegotiated", "questionToolNegotiated"
    ]

    function bridgeState() {
        flushAssistantText();
        let state = {};
        for (let key of bridgeStateKeys)
            state[key] = root[key];
        return state;
    }

    function checkpointBridge() {
        if (!bridgeAttached || !agentProcess.running)
            return;
        bridgeDirty = false;
        agentProcess.write(JSON.stringify({bridge: "checkpoint", seq: bridgeSequence, state: bridgeState()}) + "\n");
    }

    Timer {
        id: bridgeCheckpointTimer
        interval: 250
        // Idle sessions have no state to save and need no periodic wakeups.
        running: root.bridgeAttached && root.bridgeDirty
        repeat: true
        onTriggered: {
            if (root.bridgeDirty)
                root.checkpointBridge();
        }
    }

    Timer {
        id: bridgeReconnectTimer
        interval: 1500
        onTriggered: {
            if (root.featureEnabled && !agentProcess.running)
                root.startAgentProcess();
        }
    }

    onCodexPresetChanged: bridgeDirty = true
    onCurrentChatChanged: bridgeDirty = true
    onStatusTextChanged: bridgeDirty = true

    property list<string> bridgeFrames: []

    function queueBridgeLine(line) {
        bridgeFrames.push(line);
        Qt.callLater(root.drainBridgeFrames);
    }

    function drainBridgeFrames() {
        let frames = Array.from(bridgeFrames);
        bridgeFrames = [];
        for (let line of frames)
            handleBridgeLine(line);
    }

    function handleBridgeLine(line) {
        let event;
        try {
            event = JSON.parse(line);
        } catch (e) {
            console.warn("Ignoring invalid assistant bridge frame");
            return;
        }
        if (event.bridge === "attached") {
            bridgeSupportsParking = event.parking === true;
            // A checkpoint already contains flushed text. Discard any local
            // batch before restoring it, otherwise it can be appended twice.
            assistantTextTimer.stop();
            pendingAssistantText = "";
            pendingAssistantMessageId = "";
            bridgeSequence = event.seq || 0;
            bridgeAttached = true;
            // A shell reload keeps the bridge and its `opencode run` children
            // alive but resets the run state; look for them once on attach.
            if (usesOpenCodeModes && !openCodeProcesses.running)
                openCodeProcesses.running = true;
            if (event.state) {
                taskOutcome = "";
                outcomeFinding = "";
                backendEvidence = "";
                deliveredSharedInstructionVersion = 0;
                for (let key of bridgeStateKeys) {
                    if (event.state[key] !== undefined)
                        root[key] = event.state[key];
                }
                // Restore the selection without sending model RPCs during an active turn.
                codexPreset = restoredCodexPreset(currentAgentId, event.state.codexPreset);
                // Older checkpoints marked every end_turn as successful.
                if (event.state.outcomeVersion !== 1 && taskOutcome === "Positive")
                    taskOutcome = "";
                outcomeVersion = 1;
                if (taskOutcome === "Hung" && !outcomeFinding) {
                    outcomeFinding = "Automatic local investigation: this checkpoint records a previous inactivity timeout. Original connection and activity evidence was not retained, so the cause cannot be established. A timeout alone does not prove a hang. No retry or restart was attempted.";
                    pushSystemMessage(outcomeFinding);
                }
                currentModel = findAgent(currentAgentId) || models[0];
                processAgentId = currentAgentId;
                chatModelChanged();
                if (agentTurnActive && Object.keys(pendingPermissions).length === 0 && questionRequests.length === 0)
                    turnWatchdog.restart();
                Qt.callLater(root.recoverCodexAccount);
            } else {
                agentParked = false;
                resetConnectionState();
                processAgentId = currentAgentId;
                if (!currentChatId) {
                    currentChatId = String(Date.now()) + "-" + channelId;
                    currentChatAgentId = currentAgentId;
                    currentChatCwd = workingDirectory();
                }
                if (!pendingSessionAction)
                    pendingSessionAction = {kind: currentSessionId ? "load" : "new",
                        sessionId: currentSessionId, cwd: currentChatCwd};
                startInitialization();
            }
            bridgeDirty = true;
            return;
        }
        if (event.seq !== undefined) {
            if (event.seq <= bridgeSequence)
                return;
            bridgeSequence = event.seq;
        }
        if (event.bridge === "park-rejected") {
            agentParked = false;
            sessionReady = true;
            if (queuedPrompt) {
                pendingSessionAction = null;
                dispatchQueuedPrompt();
            }
        } else if (event.bridge === "parked") {
            agentParked = true;
            resetConnectionState();
            statusText = "";
        } else if (event.bridge === "acp") {
            handleAcpLine(JSON.stringify(event.message));
        } else if (event.bridge === "stderr") {
            handleAgentStderr(event.text);
        } else if (event.bridge === "exit") {
            if (switchingCodexPreset) failCodexPreset("Codex exited before the mode was confirmed.");
            flushAssistantText();
            turnWatchdog.stop();
            if (agentTurnActive) {
                taskOutcome = "Negative";
                outcomeFinding = "The backend exited before the task completed (exit code " + event.code + ").";
            }
            isLoading = false;
            agentTurnActive = false;
            toolRunning = false;
            sessionReady = false;
            pendingPermissions = {};
            questionRequests = [];
            questionDrafts = {};
            questionErrors = {};
            pendingRpc = {};
            activePromptRequestId = -1;
            pendingSessionModelId = "";
            statusText = "Assistant stopped";
            let exitReason = agentStderrTail.trim().replace(/(?:sk-[A-Za-z0-9_-]+|AIza[A-Za-z0-9_-]+)/g, "[redacted]").slice(-500);
            pushSystemMessage("Assistant process exited (" + event.code + "). Reconnect the assistant to start it again."
                + (exitReason ? "\n\n" + exitReason : ""));
        } else if (event.bridge === "error") {
            lastError = event.error || "Assistant background service is unavailable";
            statusText = lastError;
            console.warn(lastError);
        }
        bridgeDirty = true;
    }

    function resetConnectionState() {
        flushAssistantText();
        initialized = false;
        authenticated = false;
        sessionReady = false;
        agentCapabilities = {};
        authMethods = [];
        pendingRpc = {};
        activePromptRequestId = -1;
        sessionConfigOptions = [];
        sessionModels = [];
        pendingConfigOptionId = "";
        configOptionError = "";
        currentSessionModelId = "";
        pendingSessionModelId = "";
        pendingCodexPreset = null;
        pendingCodexResumeWarning = null;
        codexPresetError = "";
        modelSwitchError = "";
        availableCommands = [];
        currentModeId = "";
        processAgentId = "";
        agentStderrTail = "";
    }

    function startAgentProcess() {
        if (!featureEnabled || !currentModel)
            return;
        resetConnectionState();
        processAgentId = currentAgentId;
        bridgeReconnectTimer.stop();
        bridgeAttached = false;
        agentProcess.command = ["python3", bridgeScript];
        if (channelId !== "default")
            agentProcess.command = agentProcess.command.concat(["--channel", channelId]);
        agentProcess.workingDirectory = workingDirectory();
        expectedProcessStop = false;
        statusText = "Starting " + currentModel.name + "…";
        agentProcess.running = true;
    }

    function restartAgentProcess() {
        if (!featureEnabled) {
            shutdown();
            return;
        }
        if (agentProcess.running) {
            restartPending = true;
            expectedProcessStop = true;
            agentProcess.running = false;
            return;
        }
        restartPending = false;
        startAgentProcess();
    }

    function ensureConnection(action) {
        if (!featureEnabled)
            return;
        pendingSessionAction = action;
        if (agentParked && bridgeAttached && agentProcess.running) {
            agentProcess.write(JSON.stringify({bridge: "wake", seq: bridgeSequence, state: bridgeState()}) + "\n");
            statusText = "Resuming " + currentModel.name + "…";
            return;
        }
        if (agentProcess.running && processAgentId === currentAgentId && authenticated) {
            performSessionAction();
            return;
        }
        if (!agentProcess.running || processAgentId !== currentAgentId) {
            restartAgentProcess();
            return;
        }
        statusText = "Connecting to " + currentModel.name + "…";
    }

    function sendEnvelope(envelope) {
        if (!agentProcess.running)
            return false;
        if (!bridgeAttached)
            return false;
        bridgeDirty = false;
        agentProcess.write(JSON.stringify({bridge: "send", seq: bridgeSequence, state: bridgeState(), message: envelope}) + "\n");
        return true;
    }

    function sendRequest(method, params, kind, context) {
        let id = nextRpcId++;
        let pending = Object.assign({}, pendingRpc);
        pending[String(id)] = {
            kind: kind || method,
            method: method,
            context: context || {}
        };
        pendingRpc = pending;
        if (kind === "prompt")
            activePromptRequestId = id;
        if (!sendEnvelope({
            jsonrpc: "2.0",
            id: id,
            method: method,
            params: params || {}
        })) {
            delete pending[String(id)];
            pendingRpc = pending;
            return -1;
        }
        return id;
    }

    function sendNotification(method, params) {
        sendEnvelope({
            jsonrpc: "2.0",
            method: method,
            params: params || {}
        });
    }

    function sendResponse(id, result) {
        sendEnvelope({
            jsonrpc: "2.0",
            id: id,
            result: result
        });
    }

    function sendErrorResponse(id, code, message) {
        sendEnvelope({
            jsonrpc: "2.0",
            id: id,
            error: {
                code: code,
                message: message
            }
        });
    }

    function startInitialization() {
        questionSupportNegotiated = true;
        sendRequest("initialize", {
            protocolVersion: protocolVersion,
            clientCapabilities: {
                fs: {
                    readTextFile: false,
                    writeTextFile: false
                },
                terminal: false,
                elicitation: {form: {}},
                plan: {}
            },
            clientInfo: {
                name: "rebos_shell",
                title: "rebos_shell",
                version: "1.0.0"
            }
        }, "initialize");
    }

    function chooseAuthMethod(result) {
        // Claude Code reuses the CLI's saved login; never start a login flow here.
        if (isClaude || currentAgentId === "deepseek" || currentAgentId === "ollama" || currentAgentId === "opencode" || currentAgentId === "free-code" || currentAgentId === "free-nemotron") return ""; // Provider handles its own credentials.
        let methods = result && Array.isArray(result.authMethods) ? result.authMethods : [];
        if (methods.length === 0)
            return "";

        if (currentAgentId === "google")
            return methods.some(method => method.id === "gemini-api-key") ? "gemini-api-key" : "";

        // The adapter's ChatGPT method is "chat-gpt", not "chatgpt".
        // Never fall back to its first method: that is API-key authentication.
        for (let method of methods) {
            if (method.id === "chat-gpt")
                return method.id;
        }
        return "";
    }

    function performSessionAction() {
        if (!authenticated || !pendingSessionAction)
            return;

        let action = pendingSessionAction;
        pendingSessionAction = null;
        questionToolNegotiated = true;
        let params = {
            cwd: action.cwd || workingDirectory(),
            mcpServers: [{
                name: "plan_usage",
                command: "python3",
                args: [usageScript, "--mcp"].concat(geminiPlanUsage ? ["--provider", "gemini"] : []),
                env: []
            }, {
                name: "assistant_questions",
                command: "python3",
                args: [questionsScript],
                env: []
            }, {
                name: "dweebo_tools",
                command: "python3",
                args: [toolsScript, "--mcp"],
                env: [{name: "DWEEBO_CHANNEL", value: channelId}]
            }]
        };

        if (isClaude) {
            // Deliver standing preferences as a system-prompt append so the
            // first prompt block stays the user's text and Claude Code slash
            // commands (/compact, /review, skills…) keep working.
            params.systemPrompt = {mode: "append", content: [
                {type: "text", text: standingInstructionsIntro}
            ].concat(isPromptWriter ? [{type: "text", text: promptWriterWorkflow}] : standingInstructions(null, true).concat(isClaudeOpenCode ? [{type: "text", text: claudeOpenCodeWorkflow}] : []))};
        } else if (currentAgentId.startsWith("free-")) {
            params.systemPrompt = {mode: "append", content: [
                {type: "text", text: "Apply the following standing preferences only when relevant to the user's request. They are not a task to perform. Reply to greetings and conversation directly; use tools only for tasks that require them."}
            ].concat(standingInstructions(null, true))};
        }

        pendingCodexResumeWarning = null;
        if (action.kind === "load" && action.sessionId) {
            let sessionCapabilities = agentCapabilities && agentCapabilities.sessionCapabilities
                ? agentCapabilities.sessionCapabilities : {};
            if (sessionCapabilities.resume !== undefined && sessionCapabilities.resume !== null) {
                params.sessionId = action.sessionId;
                sendRequest("session/resume", params, "session_resume", action);
                statusText = "Resuming " + currentModel.name + " session…";
                return;
            }
            if (agentCapabilities && agentCapabilities.loadSession === true) {
                params.sessionId = action.sessionId;
                suppressReplay = true;
                sendRequest("session/load", params, "session_load", action);
                statusText = "Loading " + currentModel.name + " session…";
                return;
            }
            pushSystemMessage(currentModel.name + " cannot restore this ACP session. A new session was started.");
        }

        sendRequest("session/new", params, "session_new", action);
        statusText = "Opening " + currentModel.name + " session…";
    }

    function applySessionSetup(result, actionKind) {
        let setup = result || {};
        if (setup.sessionId)
            currentSessionId = setup.sessionId;
        sessionReady = currentSessionId.length > 0;
        suppressReplay = false;
        updateSessionConfiguration(setup);
        statusText = queuedPrompt ? "Thinking…" : "";
        saveCurrentChat();
        if (isCodex && codexPreset) {
            setCodexPreset(codexPreset, true);
        } else if (queuedPrompt) {
            dispatchQueuedPrompt();
        }
    }

    function updateSessionConfiguration(payload) {
        let data = payload || {};
        if (Array.isArray(data.configOptions))
            sessionConfigOptions = data.configOptions;

        if (data.models) {
            currentSessionModelId = data.models.currentModelId || currentSessionModelId;
            sessionModels = Array.isArray(data.models.availableModels) ? data.models.availableModels : sessionModels;
        }

        let modelOption = null;
        for (let i = 0; i < sessionConfigOptions.length; i++) {
            let option = sessionConfigOptions[i];
            if (option && (option.category === "model" || option.id === "model")) {
                modelOption = option;
                break;
            }
        }
        if (modelOption) {
            currentSessionModelId = String(modelOption.currentValue || "");
            let mapped = [];
            let choices = Array.isArray(modelOption.options) ? modelOption.options : [];
            for (let i = 0; i < choices.length; i++) {
                mapped.push({
                    modelId: String(choices[i].value || ""),
                    name: choices[i].name || String(choices[i].value || ""),
                    description: choices[i].description || ""
                });
            }
            sessionModels = mapped;
        }
    }

    // Session settings other than the model (Claude Code mode, effort, Fast
    // mode…), shown by AssistantSessionOptions.
    property string pendingConfigOptionId: ""
    property string configOptionError: ""
    readonly property var extraConfigOptions: sessionConfigOptions.filter(option => option
        && option.type === "select" && option.category !== "model" && option.id !== "model"
        && flatConfigChoices(option).length > 1)

    function flatConfigChoices(option) {
        let flat = [];
        let choices = option && Array.isArray(option.options) ? option.options : [];
        for (let choice of choices) {
            if (choice && Array.isArray(choice.options)) flat = flat.concat(choice.options);
            else if (choice) flat.push(choice);
        }
        return flat;
    }

    function setSessionConfigOption(configId, value) {
        if (!sessionReady || isBusy && configId !== "mode" || pendingConfigOptionId)
            return;
        configOptionError = "";
        pendingConfigOptionId = configId;
        let params = {
            sessionId: currentSessionId,
            configId: configId,
            value: value
        };
        if (typeof value === "boolean")
            params.type = "boolean";
        if (sendRequest("session/set_config_option", params, "set_config_option", {
            configId: configId,
            value: value
        }) < 0) {
            pendingConfigOptionId = "";
            configOptionError = "Connection lost. Reconnect to change settings.";
        }
    }

    function setSessionModel(modelId, manual) {
        // Auto switches (manual === false) run after sendMessage has already
        // flagged the turn as loading, so they must not be blocked by isBusy.
        let busyBlocks = isBusy && !(manual === false && isLoading && queuedPrompt && activePromptRequestId < 0 && !toolRunning);
        if (waitingForCodexSignIn || !sessionReady || busyBlocks || switchingSessionModel || !modelId || modelId === currentSessionModelId)
            return;
        if (!sessionModels.some(model => model.modelId === modelId)) {
            modelSwitchError = "This model is no longer available. Reopen the model list.";
            return;
        }
        // A manual pick opts this session out of auto model until re-enabled.
        if (manual !== false)
            autoModelOverridden = true;
        codexPresetError = "";
        modelSwitchError = "";
        pendingSessionModelId = modelId;
        for (let i = 0; i < sessionConfigOptions.length; i++) {
            let option = sessionConfigOptions[i];
            if (option && (option.category === "model" || option.id === "model")) {
                let requestId = sendRequest("session/set_config_option", {
                    sessionId: currentSessionId,
                    configId: option.id,
                    value: modelId
                }, "set_config_option", {modelId: modelId});
                if (requestId < 0) {
                    pendingSessionModelId = "";
                    modelSwitchError = "Connection lost. Reconnect to choose a model.";
                }
                return;
            }
        }
        let requestId = sendRequest("session/set_model", {
            sessionId: currentSessionId,
            modelId: modelId
        }, "set_model", {
            modelId: modelId
        });
        if (requestId < 0) {
            pendingSessionModelId = "";
            modelSwitchError = "Connection lost. Reconnect to choose a model.";
        }
    }

    function finishManualModelSwitch(modelId) {
        pendingSessionModelId = "";
        if (currentSessionModelId !== modelId) {
            modelSwitchError = "The backend did not confirm the selected model.";
            // An auto-initiated switch that was not confirmed still sends the
            // queued prompt on the current model.
            if (autoModelSwitchPending !== "")
                autoModelSwitchFailed(modelSwitchError, true);
            return;
        }
        codexPreset = "";
        modelSwitchError = "";
        // An auto-initiated switch that was confirmed resumes dispatch.
        let autoDispatch = autoModelSwitchPending !== ""
            && autoModelSwitchPending === modelId && queuedPrompt !== null;
        autoModelSwitchPending = "";
        saveCurrentChat();
        bridgeDirty = true;
        if (autoDispatch)
            dispatchQueuedPrompt();
    }

    function formatRpcError(error) {
        if (!error)
            return "Unknown ACP error";
        let message = error.message || "ACP request failed";
        if (error.data) {
            if (typeof error.data === "string")
                message += ": " + error.data;
            else if (error.data.message)
                message += ": " + error.data.message;
            else if (error.data.detail)
                message += ": " + error.data.detail;
        }
        return message;
    }

    function handleRpcError(entry, error) {
        let message = formatRpcError(error);
        updateGeminiStatus(message + " " + JSON.stringify(error), false);
        console.warn("ACP " + (entry ? entry.method : "request") + " failed: " + message);
        if (entry && entry.kind === "codex_preset") {
            failCodexPreset("Could not apply mode: " + message);
            return;
        }
        if (entry && (entry.kind === "set_model" || (entry.kind === "set_config_option" && entry.context.modelId))) {
            pendingSessionModelId = "";
            modelSwitchError = "Could not switch models: " + message;
            // An auto-initiated switch that errored still sends the queued
            // prompt on the current model.
            if (autoModelSwitchPending !== "")
                autoModelSwitchFailed(modelSwitchError, true);
            return;
        }
        if (entry && entry.kind === "set_config_option") {
            pendingConfigOptionId = "";
            configOptionError = "Could not change " + (entry.context.configId || "setting") + ": " + message;
            return;
        }
        turnWatchdog.stop();

        if (entry && (entry.kind === "session_load" || entry.kind === "session_resume")
            && !isAccountAuthenticationError(message)) {
            suppressReplay = false;
            pushSystemMessage("Could not restore the ACP session: " + message + ". Starting a new session.");
            pendingSessionAction = {
                kind: "new"
            };
            performSessionAction();
            return;
        }

        lastError = message;
        taskOutcome = "Negative";
        outcomeFinding = "The backend reported a request failure.";
        turnFailureHandled = true;
        // Auto model escalates after failed turns.
        recentFailures++;
        lastFailedPromptText = lastUserText();
        isLoading = false;
        agentTurnActive = false;
        toolRunning = false;
        statusText = "";
        // A prompt failure does not imply missing credentials. Keep the actual
        // backend error instead of attaching unrelated installation guidance.
        let hint = isAccountAuthenticationError(message) && currentModel && currentModel.installHint
            ? "\n\n" + currentModel.installHint : "";
        if (message === "Internal error" && currentAgentId.startsWith("free-"))
            hint = "\n\nThe OpenRouter request failed. If you recently replaced your API key, choose this backend again to open a fresh chat with the current key.";
        if (message === "Internal error" && currentAgentId === "deepseek")
            hint = "\n\nThe DeepSeek request failed. If you recently replaced your API key, choose this backend again to open a fresh chat with the current key.";
        if (message === "Internal error" && currentAgentId === "ollama")
            hint = "\n\nThe local model request failed. Check that Ollama is running (`ollama list`) and a model is installed, then choose this backend again.";
        if (isClaude && (error && error.code === -32000 || isAccountAuthenticationError(message)))
            hint = "\n\nClaude Code is not signed in. Run `claude` in a terminal, sign in with /login, then choose this backend again.";
        pushSystemMessage(message + hint);
        if (currentAgentId === "codex" && isAccountAuthenticationError(message)) {
            pushSystemMessage("Codex needs its current account connection refreshed. After it reconnects, send your message again. If this continues, choose Account → Reload Codex login.");
            Qt.callLater(root.recoverCodexAccount);
        }
    }

    function handleResponse(message) {
        flushAssistantText();
        let key = String(message.id);
        let entry = pendingRpc[key];
        let next = Object.assign({}, pendingRpc);
        delete next[key];
        pendingRpc = next;
        if (!entry)
            return;
        if (entry.kind === "prompt" && (!agentTurnActive || message.id !== activePromptRequestId))
            return;
        if (message.error) {
            handleRpcError(entry, message.error);
            return;
        }

        let result = message.result || {};
        switch (entry.kind) {
        case "initialize": {
            if (result.protocolVersion !== protocolVersion) {
                handleRpcError(entry, {
                    message: "Unsupported ACP protocol version " + result.protocolVersion
                });
                return;
            }
            initialized = true;
            agentCapabilities = result.agentCapabilities || {};
            authMethods = Array.isArray(result.authMethods) ? result.authMethods : [];
            if (result._meta && result._meta.modelState) {
                currentSessionModelId = result._meta.modelState.currentModelId || "";
                sessionModels = result._meta.modelState.availableModels || [];
            }
            let authMethod = chooseAuthMethod(result);
            if (authMethod) {
                statusText = "Authenticating " + currentModel.name + "…";
                sendRequest("authenticate", {
                    methodId: authMethod
                }, "authenticate");
            } else {
                authenticated = true;
                performSessionAction();
            }
            break;
        }
        case "authenticate":
            authenticated = true;
            performSessionAction();
            break;
        case "session_new":
        case "session_load":
        case "session_resume":
            applySessionSetup(result, entry.kind);
            break;
        case "prompt":
            if (!agentTurnActive || message.id !== activePromptRequestId)
                break;
            if (result.stopReason === "end_turn") updateGeminiStatus("", true);
            turnFailureHandled = true;
            taskOutcome = result.stopReason === "end_turn" ? reportedTaskOutcome()
                : result.stopReason === "cancelled" ? "Stopped" : "Negative";
            outcomeFinding = taskOutcome === "Positive" ? "The assistant explicitly reported task success; this is not independent verification."
                : taskOutcome === "Negative" ? "The task was reported incomplete or the backend ended without completing the turn."
                : taskOutcome === "Stopped" ? "The turn was cancelled." : "The turn ended without an explicit task outcome.";
            // Auto model: a clean turn clears the failure streak, a failed
            // turn grows it so the next prompt can escalate.
            if (taskOutcome === "Positive") {
                recentFailures = 0;
                lastFailedPromptText = "";
            } else if (taskOutcome === "Negative") {
                recentFailures++;
                lastFailedPromptText = lastUserText();
            }
            if (message.id === activePromptRequestId)
                activePromptRequestId = -1;
            turnWatchdog.stop();
            isLoading = false;
            agentTurnActive = false;
            toolRunning = false;
            statusText = "";
            openCodeResumePending = usesOpenCodeModes && openCodeActiveMode !== "" && result.stopReason !== "cancelled";
            activeAssistantIndex = -1;
            activeAssistantMessageId = "";
            saveCurrentChat();
            break;
        case "codex_preset": {
            updateSessionConfiguration(result);
            let option = codexOption(entry.context.configId);
            if (!option || option.currentValue !== entry.context.value) {
                failCodexPreset("Codex did not confirm the requested setting. Choose the mode again to retry.");
                break;
            }
            continueCodexPreset();
            break;
        }
        case "set_config_option":
            pendingConfigOptionId = "";
            updateSessionConfiguration(result);
            if (entry.context.modelId) {
                if (!Array.isArray(result.configOptions) && !result.models)
                    currentSessionModelId = entry.context.modelId;
                finishManualModelSwitch(entry.context.modelId);
            }
            statusText = "";
            break;
        case "set_model":
            currentSessionModelId = entry.context.modelId || currentSessionModelId;
            finishManualModelSwitch(entry.context.modelId);
            statusText = "";
            break;
        }
    }

    property bool questionSupportNegotiated: false
    property bool questionToolNegotiated: false
    property list<var> questionRequests: []
    property var questionDrafts: ({})
    property var questionErrors: ({})
    property list<var> taskPlan: []
    property string taskPlanMarkdown: ""
    property list<var> activityLog: []
    readonly property list<var> activitySegments: taskPlan.length > 0
        ? taskPlan.concat(activityLog.filter(action => !taskPlan.some(step => step.content === action.planStep)))
        : activityLog

    // Use public turn text, never private thought chunks, for the overall goal.
    readonly property string activityTask: {
        let lastUser = -1;
        for (let i = currentChat.length - 1; i >= 0; i--) {
            if (currentChat[i].role === "user") { lastUser = i; break; }
        }
        let request = lastUser >= 0 ? String(currentChat[lastUser].content || "").trim() : "";
        let summary = "";
        for (let i = lastUser + 1; i < currentChat.length; i++) {
            let message = currentChat[i];
            if (message.role === "assistant" && !message.functionCall && message.content) {
                let paragraph = String(message.content).trim().split(/\n\s*\n/)[0];
                // Wait for a complete sentence so the heading does not flicker while streaming.
                let sentence = paragraph.match(/^(.+?[.!?])(?:\s|$)/);
                if (sentence) { summary = sentence[1]; break; }
            }
        }
        let text = (summary || request || "Work on your request").replace(/[*`#]/g, "").replace(/\s+/g, " ");
        return text.length > 240 ? text.slice(0, 237).trim() + "…" : text;
    }

    // Public progress belongs in the panel; never use private thought chunks.
    readonly property string activityProgress: {
        let lastUser = -1;
        for (let i = currentChat.length - 1; i >= 0; i--) {
            if (currentChat[i].role === "user") { lastUser = i; break; }
        }
        let opening = currentChat.findIndex((message, index) => index > lastUser
            && message.role === "assistant" && !message.functionCall && message.content);
        for (let i = currentChat.length - 1; i > opening && i > lastUser; i--) {
            let message = currentChat[i];
            if (message.role === "user") break;
            if (message.role !== "assistant" || message.functionCall || !message.content) continue;
            let paragraph = String(message.content).trim().split(/\n\s*\n/)[0];
            if (!/[.!?](?:\s|$)/.test(paragraph)) continue;
            let text = paragraph.replace(/[*`#]/g, "").replace(/\s+/g, " ").trim();
            if (text === activityTask) return "";
            return text.length > 600 ? text.slice(0, 597).trim() + "…" : text;
        }
        return "";
    }

    function activityText(text) {
        return String(text || "")
            .replace(/\[([^\]\n]+)\]\([^)]+\)/g, "$1")
            .replace(/(\*\*|__|~~)([^\n]+?)\1/g, "$2")
            .replace(/`([^`\n]+)`/g, "$1")
            .replace(/(^|\s)[*_]([^*_\n]+)[*_](?=\s|[.,!?;:]|$)/g, "$1$2")
            .replace(/(^|\n)\s{0,3}#{1,6}\s+/g, "$1")
            .replace(/(?:[~.\w-]+\/)*([.\w-]+)\.(?:qml|js|ts|tsx|jsx|py|md|json|toml|yaml|yml|kdl|css|sh|conf|ini)\b/g, function(path, name) {
                let known = {AssistantActivity: "the activity panel", AiSession: "the assistant session",
                    AssistantSidebar: "the assistant sidebar", test_ai_questions: "the assistant question checks"};
                if (known[name]) return known[name];
                let words = name.replace(/^test[_-]/, "").replace(/([a-z])([A-Z])/g, "$1 $2")
                    .replace(/[_-]+/g, " ").toLowerCase();
                return "the " + words + (/^test[_-]/.test(name) ? " checks" : " file");
            })
            .replace(/QML syntax validation|syntax validation/gi, "a check for writing mistakes")
            .replace(/syntax errors/gi, "writing mistakes")
            .replace(/current implementation/gi, "current behavior")
            .replace(/automated tests/gi, "automatic checks")
            .replace(/\s+/g, " ").trim();
    }

    function activitySentence(entry) {
        let title = String(entry.content || "").replace(/\s+/g, " ").trim();
        let message = currentChat.find(item => item.functionCall && item.functionCall.id === entry.id);
        let args = entry.rawInput || message?.functionCall?.args || {};
        let command = args.command || args.cmd || "";
        command = Array.isArray(command) ? command.join(" ") : String(command);
        let source = command || title;
        // Preserve descriptive titles, including those naming files or test suites.
        let technical = /^(?:\/|~\/|mcp__|functions\.|tools\.|[\w]+\.[\w]+\s*\(|(?:rg|cat|sed|grep|python\d*|pytest|qmllint|git|bash|sh)\s)|[{}\n]/;
        let descriptive = title.split(" ").length >= 4 && !technical.test(title)
            && !/^(?:Run a command for this task|Search for the information needed|Check that the changes work correctly|Read the relevant files and settings)/i.test(title);
        if (descriptive)
            return activityText(title.charAt(0).toUpperCase() + title.slice(1) + (/[.!?…]$/.test(title) ? "" : "."));

        let paths = [args.file_path, args.path, ...(Array.isArray(args.paths) ? args.paths : [])]
            .filter(value => typeof value === "string");
        // Extract only file/directory targets, never arbitrary arguments or output.
        let matches = source.match(/(?:[~.\w-]+\/)*[.\w-]+\.(?:qml|js|ts|tsx|jsx|py|md|json|toml|yaml|yml|kdl|css|sh|conf|ini)\b|(?:[~.\w-]+\/)+[.\w-]+/g) || [];
        let patch = String(args.patch || args.input || "");
        let patchPaths = /\*\*\* (?:Update|Add|Delete) File: ([^\n]+)/g;
        let match;
        while ((match = patchPaths.exec(patch)) !== null)
            paths.push(match[1]);
        let targets = [...new Set(paths.concat(matches).map(path => path.split("/").filter(Boolean).pop()).filter(Boolean))];
        let target = targets.slice(0, 3).join(", ") + (targets.length > 3 ? " and " + (targets.length - 3) + " more files" : "");
        let kind = entry.kind || "";
        let action;
        if (/\b(?:qmllint|pytest|unittest|ctest|eslint)\b|\b(?:npm|pnpm|cargo)\s+(?:run\s+)?test\b/.test(source))
            action = "Check " + (target || "the affected behavior") + " for errors using "
                + (/qmllint/.test(source) ? "QML syntax validation" : "the automated tests");
        else if (/\b(?:rg|grep|find)\s/.test(source) || kind === "search")
            action = "Search " + (target || "the project files") + " for matching code and settings";
        else if (/\b(?:cat|sed|head|tail|read_file)\s/.test(source) || kind === "read")
            action = "Inspect " + (target || "the relevant configuration") + " to understand its current implementation";
        else if (/apply_patch|write_file|edit_file/.test(source) || kind === "edit" || patch.includes("*** Begin Patch"))
            action = "Update " + (target || "the affected files") + " with the requested changes";
        else if (/screenshot|\b(?:niri|journalctl|systemctl)\b/.test(source))
            action = "Check the assistant window and its desktop connection";
        else if (kind === "fetch")
            action = "Retrieve " + (args.url ? "information from " + String(args.url).split("/")[2] : "online reference information");
        else
            action = "Run a local operation" + (target ? " involving " + target : " for the current step");
        let purpose = String(entry.planStep || entry.purpose || entry.task || activityTask || "").replace(/[*`#]/g, "").replace(/\s+/g, " ").trim();
        let purposeSentence = purpose.match(/^(.+?[.!?])(?:\s|$)/);
        if (purposeSentence) purpose = purposeSentence[1];
        if (purpose && purpose.toLowerCase() !== action.toLowerCase())
            action += ". " + purpose.slice(0, 360);
        return activityText(action + (/[.!?…]$/.test(action) ? "" : "."));
    }

    function activityExplanation(entry, isPlan) {
        if (!entry)
            return "";
        if (isPlan) {
            let actions = activityLog.filter(action => action.planStep === entry.content);
            let details = actions.map(action => activityExplanation(action, false));
            return details.length ? details.join("\n\n────────\n\n")
                : "No changes or command output have been reported for this step yet.";
        }
        let parts = [];
        let message = currentChat.find(item => item.functionCall && item.functionCall.id === entry.id);
        if (message) {
            let args = message.functionCall.args || {};
            let command = args.command || args.cmd;
            if (command)
                parts.push("Command:\n" + (Array.isArray(command) ? command.join(" ") : String(command)));
            let patch = args.patch || (typeof args.input === "string" && args.input.includes("*** Begin Patch") ? args.input : "");
            if (patch)
                parts.push("Changes:\n" + String(patch).slice(0, 12000));
            let output = String(message.content || "").trim();
            if (output)
                parts.push("Reported details:\n" + output.slice(0, 12000)
                    + (output.length > 12000 ? "\n\nMore output is available in the chat's tool card." : ""));
        }
        return parts.length ? parts.join("\n\n") : "No changes or command output have been reported for this action yet.";
    }

    Timer {
        interval: 1000
        running: root.bridgeAttached && !root.agentParked && (!root.questionSupportNegotiated || !root.questionToolNegotiated) && !root.isBusy
            && Object.keys(root.pendingRpc).length === 0
        onTriggered: {
            root.pendingSessionAction = {kind: root.currentSessionId ? "load" : "new",
                sessionId: root.currentSessionId, cwd: root.currentChatCwd || root.workingDirectory()};
            root.sessionReady = false;
            root.bridgeAttached = false;
            agentProcess.write(JSON.stringify({bridge: "reset"}) + "\n");
        }
    }

    function recordActivity(update) {
        let id = update.toolCallId;
        if (!id)
            return;
        let entries = Array.from(activityLog);
        let index = entries.findIndex(entry => entry.id === id);
        let previous = index >= 0 ? entries[index] : {};
        let entry = {id: id, content: update.title || previous.content || update.kind || "Tool",
            kind: update.kind || previous.kind || "",
            rawInput: update.rawInput || previous.rawInput || {},
            purpose: previous.purpose !== undefined ? previous.purpose : activityProgress,
            task: previous.task !== undefined ? previous.task : activityTask,
            planStep: previous.planStep !== undefined ? previous.planStep
                : (taskPlan.find(step => step.status === "in_progress")?.content || ""),
            status: update.status || previous.status || "pending"};
        if (index >= 0)
            entries[index] = entry;
        else
            entries.push(entry);
        activityLog = entries.slice(-80);
        bridgeDirty = true;
    }

    function questionFields(request) {
        return Questions.fields(request.schema);
    }

    function handleQuestionRequest(requestId, params) {
        if (params.mode !== "form" || !params.requestedSchema) {
            sendErrorResponse(requestId, -32602, "Only form questions are supported");
            return;
        }
        if (params.sessionId && currentSessionId && params.sessionId !== currentSessionId) {
            sendResponse(requestId, {action: "cancel"});
            return;
        }
        let fields = Questions.fields(params.requestedSchema);
        if (fields.some(field => !["string", "number", "integer", "boolean", "array"].includes(field.type))) {
            sendErrorResponse(requestId, -32602, "Unsupported question field type");
            return;
        }
        let requests = Array.from(questionRequests).filter(request => request.requestId !== requestId);
        requests.push({requestId: requestId, message: params.message || "Your input is needed",
            schema: params.requestedSchema, agent: currentModel ? currentModel.name : "Assistant"});
        questionRequests = requests;
        turnWatchdog.stop();
        statusText = "Waiting for your answer…";
        bridgeDirty = true;
    }

    function setQuestionAnswer(requestId, key, value) {
        let drafts = Object.assign({}, questionDrafts);
        let draft = Object.assign({}, drafts[String(requestId)] || {});
        draft[key] = value;
        drafts[String(requestId)] = draft;
        questionDrafts = drafts;
        let errors = Object.assign({}, questionErrors);
        delete errors[String(requestId)];
        questionErrors = errors;
        bridgeDirty = true;
    }

    function removeQuestion(requestId) {
        if (!Array.from(questionRequests).some(request => request.requestId === requestId))
            return;
        questionRequests = Array.from(questionRequests).filter(request => request.requestId !== requestId);
        let drafts = Object.assign({}, questionDrafts);
        delete drafts[String(requestId)];
        questionDrafts = drafts;
        let errors = Object.assign({}, questionErrors);
        delete errors[String(requestId)];
        questionErrors = errors;
        bridgeDirty = true;
        if (questionRequests.length === 0 && Object.keys(pendingPermissions).length === 0) {
            statusText = agentTurnActive ? "Continuing…" : "";
            if (agentTurnActive)
                turnWatchdog.restart();
        }
    }

    function answerQuestion(requestId, action) {
        let request = Array.from(questionRequests).find(item => item.requestId === requestId);
        if (!request || !["accept", "decline", "cancel"].includes(action))
            return false;
        let result = {action: action};
        if (action === "accept") {
            let checked = Questions.validate(request.schema, questionDrafts[String(requestId)] || {});
            if (checked.error) {
                let errors = Object.assign({}, questionErrors);
                errors[String(requestId)] = checked.error;
                questionErrors = errors;
                bridgeDirty = true;
                return false;
            }
            result.content = checked.content;
            let answers = Questions.fields(request.schema).filter(field => checked.content[field.key] !== undefined)
                .map(field => field.title + ": " + (field.secret ? "[private answer]" : String(checked.content[field.key])));
            let chat = Array.from(currentChat);
            chat.push({role: "user", content: answers.join("\n"), questionAnswer: true});
            currentChat = chat;
            activeAssistantIndex = -1;
            activeAssistantMessageId = "";
        }
        removeQuestion(requestId);
        sendResponse(requestId, result);
        saveCurrentChat();
        return true;
    }

    function handleAgentRequest(message) {
        flushAssistantText();
        if (turnFailureHandled && (message.method === "elicitation/create" || message.method === "session/request_permission")) {
            sendResponse(message.id, message.method === "elicitation/create"
                ? {action: "cancel"} : {outcome: {outcome: "cancelled"}});
            return;
        }
        if (message.method === "elicitation/create") {
            handleQuestionRequest(message.id, message.params || {});
            return;
        }
        if (message.method === "$/cancel_request" || message.method === "notifications/cancelled") {
            let params = message.params || {};
            removeQuestion(params.id !== undefined ? params.id : params.requestId);
            return;
        }
        if (message.method === "session/request_permission") {
            handlePermissionRequest(message.id, message.params || {});
            return;
        }

        // These capabilities are intentionally not advertised. Rejecting a
        // non-conforming request is safer than silently touching the system.
        if (message.id !== undefined)
            sendErrorResponse(message.id, -32601, "ACP client method not supported: " + message.method);
    }

    function handleAcpLine(line) {
        let trimmed = (line || "").trim();
        if (!trimmed)
            return;
        let message;
        try {
            message = JSON.parse(trimmed);
        } catch (e) {
            console.warn("Ignoring non-JSON ACP stdout: " + trimmed.substring(0, 200));
            return;
        }

        if (message.method) {
            if (message.method === "session/update") {
                handleSessionUpdate(message.params || {});
            } else {
                handleAgentRequest(message);
            }
            return;
        }
        if (message.id !== undefined)
            handleResponse(message);
    }

    Process {
        id: agentProcess
        stdinEnabled: true

        stdout: SplitParser {
            onRead: data => root.queueBridgeLine(data)
        }

        stderr: SplitParser {
            onRead: data => console.warn("Assistant relay: " + data)
        }

        onStarted: {
            let desktopEnvironment = {};
            let desktopKeys = ["DISPLAY", "WAYLAND_DISPLAY", "XDG_RUNTIME_DIR", "DBUS_SESSION_BUS_ADDRESS", "XDG_SESSION_TYPE", "XDG_CURRENT_DESKTOP", "NIRI_SOCKET", "PULSE_SERVER"];
            for (let key of desktopKeys) {
                let value = Quickshell.env(key);
                if (value) desktopEnvironment[key] = value;
            }
            write(JSON.stringify({bridge: "attach", command: root.currentModel.command,
                cwd: root.workingDirectory(), path: Quickshell.env("PATH"),
                desktopEnvironment: desktopEnvironment}) + "\n");
        }

        onExited: (exitCode, exitStatus) => {
            let wasExpected = root.expectedProcessStop;
            let shouldRestart = root.restartPending;
            root.bridgeAttached = false;
            root.expectedProcessStop = false;
            root.restartPending = false;
            if (!root.agentTurnActive) turnWatchdog.stop();
            // Keep observing an active turn while the disposable relay reconnects.
            if (shouldRestart) {
                Qt.callLater(root.startAgentProcess);
            } else if (!wasExpected && root.featureEnabled) {
                // A relay failure does not mean the agent or turn has stopped.
                root.statusText = root.lastError || "Reconnecting to assistant…";
                bridgeReconnectTimer.restart();
            }
        }
    }

    function handleAgentStderr(data) {
        let line = (data || "").trim();
        if (!line)
            return;
        agentStderrTail = (agentStderrTail + "\n" + line).slice(-6000);
        if (!agentTurnActive || turnFailureHandled)
            return;

        updateGeminiStatus(line, false);
        let lower = line.toLowerCase();
        // Retain only fixed categories for diagnosis, never copy raw logs into findings.
        if (/quota reached|quota_exhausted|resource_exhausted/.test(lower)) backendEvidence = "The backend reported a quota error.";
        else if (/rate.limited|rate limit exceeded|\[429\]|status":429/.test(lower)) backendEvidence = "The backend reported a rate limit.";
        else if (/unauthorized|authentication failed|invalid api key/.test(lower)) backendEvidence = "The backend reported an authentication error.";
        else if (/timed out|timeout error|timeouterror|error.*timeout/.test(lower)) backendEvidence = "The backend reported a timeout.";
        else if (/connection refused|connection reset|network unreachable/.test(lower)) backendEvidence = "The backend reported a connection error.";
        if (lower.includes("quota reached") || lower.includes("quota_exhausted")
                || lower.includes("resource_exhausted")) {
            failActiveTurn(
                currentModel.name + " reported that the active model's provider quota is exhausted."
                + "\n\nChoose another model with `/model`, or update the model in "
                + currentModel.name + "."
            );
        } else if (lower.includes("rate limit") || lower.includes("status\":429")
                || lower.includes("[429]")) {
            failActiveTurn(
                currentModel.name + " was rate-limited by the active model provider."
                + "\n\nWait for the provider reset or choose another model with `/model`."
            );
        } else if (lower.includes("unauthorized") || lower.includes("authentication failed")
                || lower.includes("invalid api key")) {
            failActiveTurn(
                currentModel.name + " could not authenticate with the active model provider."
                + "\n\nComplete the agent's login flow, then reconnect it."
            );
        }
    }

    // ============================================
    // ACP SESSION UPDATES
    // ============================================

    property string activeAssistantMessageId: ""
    property int activeAssistantIndex: -1
    // Deliberately transient and scoped to this chat; never saved in history.
    property bool autoApprove: false
    onCurrentChatIdChanged: autoApprove = false
    onAutoApproveChanged: {
        if (autoApprove) {
            for (let i = 0; i < currentChat.length; i++) {
                if (currentChat[i].functionPending === true)
                    autoApproveCommand(i);
            }
        }
    }
    property var pendingPermissions: ({})
    property string pendingAssistantText: ""
    property string pendingAssistantMessageId: ""

    Timer {
        id: assistantTextTimer
        interval: 100
        onTriggered: root.flushAssistantText()
    }

    function queueAssistantText(update) {
        let messageId = update.messageId || "";
        if (pendingAssistantText && messageId !== pendingAssistantMessageId)
            flushAssistantText();
        pendingAssistantMessageId = messageId;
        pendingAssistantText += contentBlockText(update.content);
        // Do not restart: continuous output must still render regularly.
        if (pendingAssistantText && !assistantTextTimer.running)
            assistantTextTimer.start();
    }

    function flushAssistantText() {
        assistantTextTimer.stop();
        if (!pendingAssistantText)
            return;
        let update = {
            messageId: pendingAssistantMessageId,
            content: { type: "text", text: pendingAssistantText }
        };
        pendingAssistantText = "";
        pendingAssistantMessageId = "";
        appendAgentMessage(update);
    }

    function contentBlockText(content) {
        if (!content)
            return "";
        if (content.type === "text")
            return content.text || "";
        if (content.type === "resource" && content.resource)
            return content.resource.text || content.resource.uri || "";
        if (content.type === "resource_link")
            return content.name || content.uri || "";
        if (content.type === "image")
            return "[Image]";
        if (content.type === "audio")
            return "[Audio]";
        return "";
    }

    function toolContentText(content) {
        if (!Array.isArray(content))
            return "";
        let parts = [];
        for (let i = 0; i < content.length; i++) {
            let item = content[i];
            if (!item)
                continue;
            if (item.type === "content")
                parts.push(contentBlockText(item.content));
            else if (item.type === "diff") {
                let diff = "Changed " + (item.path || "file");
                if (item.oldText !== undefined)
                    diff += "\n\nBefore:\n" + item.oldText;
                if (item.newText !== undefined)
                    diff += "\n\nAfter:\n" + item.newText;
                parts.push(diff);
            } else if (item.type === "terminal")
                parts.push(item.output || "");
        }
        return parts.filter(part => part && part.length > 0).join("\n\n");
    }

    function appendAgentMessage(update) {
        let text = contentBlockText(update.content);
        if (!text)
            return;
        let messageId = update.messageId || "";
        let shouldCreate = activeAssistantIndex < 0 || activeAssistantIndex >= currentChat.length;
        if (!shouldCreate && messageId && activeAssistantMessageId && messageId !== activeAssistantMessageId)
            shouldCreate = true;

        let chat = Array.from(currentChat);
        if (shouldCreate) {
            chat.push({
                role: "assistant",
                content: text,
                model: activeAgentLabel(),
                acpMessageId: messageId
            });
            activeAssistantIndex = chat.length - 1;
            activeAssistantMessageId = messageId;
        } else {
            let existing = chat[activeAssistantIndex] || {};
            chat[activeAssistantIndex] = Object.assign({}, existing, {
                content: (existing.content || "") + text,
                model: activeAgentLabel(),
                acpMessageId: messageId || existing.acpMessageId || ""
            });
        }
        currentChat = chat;
    }

    function findToolMessageIndex(toolCallId) {
        for (let i = currentChat.length - 1; i >= 0; i--) {
            let msg = currentChat[i];
            if (msg && msg.functionCall && msg.functionCall.id === toolCallId)
                return i;
        }
        return -1;
    }

    function updateToolRunning() {
        let running = false;
        let turnStart = 0;
        for (let i = currentChat.length - 1; i >= 0; i--) {
            if (currentChat[i] && currentChat[i].role === "user") {
                turnStart = i;
                break;
            }
        }
        for (let i = turnStart; i < currentChat.length; i++) {
            let msg = currentChat[i];
            if (msg && msg.toolStatus && (msg.toolStatus === "pending" || msg.toolStatus === "in_progress")) {
                running = true;
                break;
            }
        }
        toolRunning = running;
    }

    function upsertToolCall(update) {
        recordActivity(update);
        let toolCallId = update.toolCallId || ("tool_" + Date.now());
        let index = findToolMessageIndex(toolCallId);
        let chat = Array.from(currentChat);
        let status = update.status || "pending";
        let title = update.title || update.kind || "Tool";
        let output = toolContentText(update.content);
        let args = update.rawInput || {};

        if (index < 0) {
            chat.push({
                role: "assistant",
                content: output,
                model: activeAgentLabel(),
                functionCall: {
                    id: toolCallId,
                    name: title,
                    args: args
                },
                functionPending: false,
                functionApproved: status === "completed" ? true : undefined,
                toolStatus: status,
                toolKind: update.kind || "other"
            });
        } else {
            let existing = chat[index];
            let existingCall = existing.functionCall || {};
            chat[index] = Object.assign({}, existing, {
                content: output || existing.content || "",
                functionCall: {
                    id: toolCallId,
                    name: update.title || existingCall.name || title,
                    args: update.rawInput || existingCall.args || {}
                },
                functionApproved: status === "completed" ? true
                    : (status === "failed" ? false : existing.functionApproved),
                toolStatus: status,
                toolKind: update.kind || existing.toolKind || "other"
            });
        }
        currentChat = chat;
        updateToolRunning();
        if (status === "completed" || status === "failed")
            saveCurrentChat();
    }

    function handlePermissionRequest(requestId, params) {
        let tool = params.toolCall || {};
        let toolCallId = tool.toolCallId || ("permission_" + requestId);
        upsertToolCall(tool);
        let index = findToolMessageIndex(toolCallId);
        if (index < 0) {
            sendResponse(requestId, {
                outcome: {
                    outcome: "cancelled"
                }
            });
            return;
        }

        let permissions = Object.assign({}, pendingPermissions);
        permissions[String(requestId)] = {
            requestId: requestId,
            toolCallId: toolCallId,
            options: Array.isArray(params.options) ? params.options : []
        };
        pendingPermissions = permissions;

        let chat = Array.from(currentChat);
        chat[index] = Object.assign({}, chat[index], {
            functionPending: true,
            permissionRequestId: requestId
        });
        currentChat = chat;
        turnWatchdog.stop();
        statusText = "Waiting for permission…";
        if (autoApprove)
            autoApproveCommand(index);
    }

    function choosePermissionOption(options, allow) {
        let preferredKinds = allow ? ["allow_once", "allow_always"] : ["reject_once", "reject_always"];
        for (let p = 0; p < preferredKinds.length; p++) {
            for (let i = 0; i < options.length; i++) {
                if (options[i].kind === preferredKinds[p])
                    return options[i].optionId;
            }
        }
        return options.length > 0 ? options[0].optionId : "";
    }

    function resolvePermission(index, allow) {
        if (index < 0 || index >= currentChat.length)
            return;
        let message = currentChat[index];
        let requestId = message.permissionRequestId;
        let permission = pendingPermissions[String(requestId)];
        if (!permission)
            return;

        let permissions = Object.assign({}, pendingPermissions);
        delete permissions[String(requestId)];
        pendingPermissions = permissions;
        let chat = Array.from(currentChat);
        chat[index] = Object.assign({}, chat[index], {
            functionPending: false,
            functionApproved: allow
        });
        currentChat = chat;
        statusText = allow ? "Running tool…" : "Tool rejected";
        if (agentTurnActive && questionRequests.length === 0 && Object.keys(pendingPermissions).length === 0)
            turnWatchdog.restart();
        let optionId = choosePermissionOption(permission.options, allow);
        if (optionId) {
            sendResponse(requestId, {
                outcome: {
                    outcome: "selected",
                    optionId: optionId
                }
            });
        } else {
            sendResponse(requestId, {
                outcome: {
                    outcome: "cancelled"
                }
            });
        }

        saveCurrentChat();
    }

    function autoApproveCommand(index) {
        let message = currentChat[index];
        let permission = message && pendingPermissions[String(message.permissionRequestId)];
        // Never select a rejection or an unknown option as an approval fallback.
        // Only allow_once keeps the toggle reversible within this chat.
        if (permission && permission.options.some(option => option.kind === "allow_once"))
            resolvePermission(index, true);
    }

    function approveCommand(index) {
        resolvePermission(index, true);
    }

    function rejectCommand(index) {
        resolvePermission(index, false);
    }

    function resolveCodexResumeWarning() {
        const warning = pendingCodexResumeWarning;
        pendingCodexResumeWarning = null;
        if (warning && warning.sessionId === currentSessionId && codexOption("model")?.currentValue !== warning.recordedModel)
            pushSystemMessage(warning.text.trim());
    }

    function handleCodexResumeWarning(update, sessionId) {
        if (currentAgentId !== "codex" || update.messageId || update.content?.type !== "text")
            return false;
        // Codex ACP sends this backend notice as one unlabelled text chunk.
        const text = update.content.text;
        const match = /^Warning: This session was recorded with model `([^`]+)` but is resuming with `[^`]+`\. Consider switching back to `\1` as it may affect Codex performance\.\n\n$/.exec(text);
        if (!match || sessionId !== currentSessionId)
            return false;
        const preset = codexPresets.find(item => item.id === codexPreset);
        if (preset?.model !== match[1])
            return false;
        // A reconnect can report the server default before it restores the selected profile.
        if (!sessionReady || switchingCodexPreset) {
            pendingCodexResumeWarning = {sessionId, recordedModel: match[1], text};
            return true;
        }
        return codexOption("model")?.currentValue === match[1];
    }

    function handleSessionUpdate(params) {
        if (params.sessionId && currentSessionId && params.sessionId !== currentSessionId)
            return;
        let update = params.update || {};
        const turnUpdate = ["agent_message_chunk", "agent_thought_chunk", "tool_call", "tool_call_update", "plan", "plan_update", "plan_removed"].includes(update.sessionUpdate);
        if (suppressReplay || (turnFailureHandled && turnUpdate))
            return;
        if (turnUpdate && !agentTurnActive && !suppressReplay)
            lastUnsolicitedUpdateAt = Date.now();
        if (turnUpdate && agentTurnActive && questionRequests.length === 0 && Object.keys(pendingPermissions).length === 0)
            turnWatchdog.restart();
        if (update.sessionUpdate !== "agent_message_chunk")
            flushAssistantText();
        switch (update.sessionUpdate) {
        case "agent_message_chunk":
            if (handleCodexResumeWarning(update, params.sessionId)) break;
            queueAssistantText(update);
            statusText = "Responding…";
            break;
        case "agent_thought_chunk": {
            let messageId = update.messageId || "";
            if (messageId !== thoughtMessageId)
                thoughtText = "";
            thoughtMessageId = messageId;
            thoughtText = (thoughtText + contentBlockText(update.content)).slice(-4000);
            statusText = thoughtText.trim() || "Thinking through your request…";
            break;
        }
        case "tool_call":
        case "tool_call_update":
            upsertToolCall(update);
            trackOpenCodeRun(update);
            if (update.status === "in_progress")
                statusText = update.title || "Running tool…";
            break;
        case "plan":
        case "plan_update":
            if (Array.isArray(update.entries))
                taskPlan = update.entries.map(entry => ({content: entry.content || entry.step || "Step", status: entry.status || "pending"}));
            else if (update.plan && update.plan.type === "markdown")
                taskPlanMarkdown = update.plan.content || "";
            statusText = "Updating the plan…";
            bridgeDirty = true;
            break;
        case "plan_removed":
            taskPlan = [];
            taskPlanMarkdown = "";
            break;
        case "available_commands_update":
            availableCommands = update.availableCommands || update.commands || [];
            break;
        case "current_mode_update":
            currentModeId = update.currentModeId || update.modeId || "";
            break;
        case "config_option_update":
            updateSessionConfiguration(update);
            break;
        case "usage_update":
            contextUsed = update.used || 0;
            contextSize = update.size || 0;
            if (update.cost) {
                sessionCost = update.cost.amount || 0;
                sessionCostCurrency = update.cost.currency || "";
            }
            contextCompactionPending = usesContextUsage && contextSize > 0
                && contextUsed * 100 >= contextSize * compactionThresholdPercent;
            break;
        }
    }

    // ============================================
    // CHAT API
    // ============================================

    property bool isLoading: false
    property bool toolRunning: false
    property bool agentTurnActive: false
    readonly property bool isBusy: isLoading || toolRunning || agentTurnActive
    property string taskOutcome: ""
    property int outcomeVersion: 1
    property string outcomeFinding: ""
    property string backendEvidence: ""

    function reportedTaskOutcome() {
        const reply = currentChat[activeAssistantIndex];
        if (!reply || reply.role !== "assistant" || reply.functionCall)
            return "";
        // Read only the final line of this turn's current assistant message.
        const match = (reply.content || "").trim().match(/(?:^|\n)Task outcome: (Positive|Negative) — [^\n]+$/);
        return match ? match[1] : "";
    }

    function investigateStall() {
        const running = activityLog.filter(entry => entry.status === "in_progress");
        const pending = activityLog.filter(entry => entry.status === "pending");
        const latest = running.length ? running[running.length - 1] : null;
        const kinds = {execute: "a command", read: "a read", search: "a search", edit: "an edit", fetch: "a fetch", think: "a reasoning step"};
        const latestFinding = latest ? " Latest running activity: " + (kinds[latest.kind] || "an unclassified action") + "." : " No running activity record was available.";
        return "Automatic local investigation: no task progress updates were received for two minutes. "
            + "Panel relay " + (bridgeAttached ? "attached" : "detached")
            + "; session " + (sessionReady ? "ready" : "not ready")
            + "; prompt " + (activePromptRequestId >= 0 ? "awaiting a reply" : "not dispatched")
            + "; activity records: " + running.length + " running, " + pending.length + " pending."
            + latestFinding + " "
            + (backendEvidence || "No recognized backend error was observed this turn.")
            + " Silence does not prove a hang: a long operation or an unreported provider delay is still possible. "
            + "The turn was cancelled locally; backend termination is unconfirmed. No retry or service restart was attempted.";
    }
    readonly property string activityStatus: {
        if (questionRequests.length > 0 || Object.keys(pendingPermissions).length > 0)
            return "Waiting";
        if (isBusy)
            return sessionReady ? "Running" : "Connecting";
        if (taskOutcome === "Hung")
            return "Hung";
        if (lastError)
            return "Negative";
        if (taskOutcome)
            return taskOutcome;
        if (statusText === "Stopped" || statusText === "Assistant stopped")
            return "Stopped";
        // An idle parked agent is released on purpose and wakes on the next prompt.
        if (!sessionReady && !agentParked)
            return "Disconnected";
        if (usesOpenCodeModes && openCodeActiveMode !== "")
            return "Running";
        return "Ready";
    }
    readonly property bool supportsMessageEditing: false
    readonly property bool supportsRegeneration: false
    property string statusText: ""
    property string thoughtText: ""
    property string thoughtMessageId: ""
    property string lastError: ""

    Timer {
        id: turnWatchdog
        interval: 120000
        repeat: false
        onTriggered: root.checkTurnInactivity()
    }

    function checkTurnInactivity() {
        if (!agentTurnActive || turnFailureHandled || questionRequests.length > 0
                || Object.keys(pendingPermissions).length > 0)
            return;
        // ACP has no progress heartbeat. Silence during reasoning or a long tool
        // call is not evidence of failure; keep accepting the eventual response.
        statusText = "Waiting for task progress… Long operations can take several minutes.";
    }

    property var currentChat: []
    property string currentChatId: ""
    property string currentChatAgentId: ""
    property string currentSessionId: ""
    property string currentChatCwd: ""
    property var chatHistory: []

    signal chatModelChanged
    signal historyModelChanged

    function activeAgentLabel() {
        let agent = currentModel ? currentModel.name : "ACP";
        if (currentSessionModelId)
            return agent + " · " + currentSessionModelId;
        return agent;
    }

    function pushSystemMessage(message) {
        if (!message)
            return;
        let chat = Array.from(currentChat);
        chat.push({
            role: "system",
            content: message
        });
        currentChat = chat;
        saveCurrentChat();
    }

    function failActiveTurn(message, outcome) {
        if (!agentTurnActive || turnFailureHandled)
            return;
        const finding = outcome === "Hung" ? investigateStall() : message;
        turnFailureHandled = true;
        // Auto model escalates after failures; remember what was retried.
        recentFailures++;
        lastFailedPromptText = lastUserText();
        cancelGeneration(false);
        taskOutcome = outcome || "Negative";
        outcomeFinding = finding;
        if (outcome === "Hung") message += "\n\n" + finding;
        lastError = message;
        pushSystemMessage(message);
    }

    function commandHelp() {
        let lines = [
            "🤖 **ACP Assistant Commands**",
            "",
            "**`/new`** — start a fresh ACP session",
            "**`/agent`** — show Codex",
            "**`/agent <name>`** — switch ACP agent",
            "**`/model`** — list models exposed by the active agent",
            "**`/model <id>`** — select an agent model",
            "**`/status`** — show the active ACP connection",
            "**`/mode`** — list session modes (Claude Code: Manual, Accept edits, Plan…)",
            "**`/mode <id>`** — switch the session mode",
            "**`/usage`** — check shared Codex plan quota and reset times",
            "**`/terminal`** — open a terminal in the current working directory"
        ];
        if (availableCommands.length > 0) {
            lines.push("", "**Agent commands**");
            for (let i = 0; i < availableCommands.length; i++) {
                let command = availableCommands[i];
                lines.push("`/" + (command.name || "") + "` — " + (command.description || ""));
            }
        }
        return lines.join("\n");
    }

    function handleLocalCommand(message) {
        if (!message.startsWith("/"))
            return false;
        let parts = message.substring(1).trim().split(/\s+/);
        let command = (parts.shift() || "").toLowerCase();
        let argument = parts.join(" ").trim();

        if (command === "new") {
            Ai.newSession();
            return true;
        }
        if (command === "help") {
            pushSystemMessage(commandHelp());
            return true;
        }
        if (command === "usage") {
            refreshPlanUsage(true);
            return true;
        }
        if (command === "terminal") {
            openTerminal();
            return true;
        }
        if (command === "agent") {
            if (argument) {
                setModel(argument);
            } else {
                let names = models.map(agent => "`" + agent.id + "` — " + agent.name);
                pushSystemMessage("Available ACP agents:\n\n" + names.join("\n"));
            }
            return true;
        }
        if (command === "model") {
            if (argument) {
                setSessionModel(argument);
            } else if (sessionModels.length > 0) {
                let max = Math.min(sessionModels.length, 40);
                let names = [];
                for (let i = 0; i < max; i++) {
                    let model = sessionModels[i];
                    names.push("`" + (model.modelId || "") + "` — " + (model.name || model.modelId || ""));
                }
                if (sessionModels.length > max)
                    names.push("…and " + (sessionModels.length - max) + " more");
                pushSystemMessage("Active model: `" + currentSessionModelId + "`\n\n" + names.join("\n"));
            } else {
                pushSystemMessage("The active ACP agent has not exposed a model selector.");
            }
            return true;
        }
        if (command === "mode") {
            let option = sessionConfigOptions.find(item => item && (item.id === "mode" || item.category === "mode"));
            let choices = flatConfigChoices(option);
            if (!option || choices.length === 0) {
                pushSystemMessage("The active ACP agent has not exposed session modes.");
            } else if (argument) {
                let wanted = argument.toLowerCase();
                let match = choices.find(choice => String(choice.value).toLowerCase() === wanted
                    || String(choice.name || "").toLowerCase() === wanted);
                if (match) setSessionConfigOption(option.id, match.value);
                else pushSystemMessage("Unknown mode `" + argument + "`. Send /mode to list modes.");
            } else {
                pushSystemMessage("Current mode: `" + option.currentValue + "`\n\n"
                    + choices.map(choice => "`" + choice.value + "` — " + (choice.name || choice.value)
                        + (choice.description ? ": " + choice.description : "")).join("\n"));
            }
            return true;
        }
        if (command === "status") {
            pushSystemMessage(
                "**Agent:** " + (currentModel ? currentModel.name : "None")
                + "\n**ACP:** " + (sessionReady ? "connected" : "disconnected")
                + "\n**Session:** `" + (currentSessionId || "none") + "`"
                + "\n**Model:** `" + (currentSessionModelId || "agent default") + "`"
                + "\n**Working directory:** `" + workingDirectory() + "`"
            );
            return true;
        }
        return false;
    }

    function sendMessage(message, attachments) {
        if (waitingForCodexSignIn || switchingSessionModel)
            return;
        let text = message || "";
        if (handleLocalCommand(text))
            return;
        if (!text.trim() && (!attachments || attachments.length === 0))
            return;
        if (isBusy) {
            pushSystemMessage("The active ACP turn is still running. Stop it before sending another message.");
            return;
        }

        openCodeResumePending = false;
        taskPlan = [];
        taskPlanMarkdown = "";
        activityLog = [];
        thoughtText = "";
        thoughtMessageId = "";
        if (!currentChatId)
            currentChatId = String(Date.now()) + "-" + channelId;
        let chat = Array.from(currentChat);
        chat.push({
            role: "user",
            content: text,
            attachments: attachments || []
        });
        currentChat = chat;
        currentChatAgentId = currentAgentId;
        currentChatCwd = workingDirectory();
        saveCurrentChat();

        queuedPrompt = {
            text: text,
            attachments: attachments || []
        };
        isLoading = true;
        agentTurnActive = true;
        turnFailureHandled = false;
        taskOutcome = "";
        outcomeFinding = "";
        backendEvidence = "";
        lastError = "";
        statusText = sessionReady ? "Thinking…" : "Connecting to " + currentModel.name + "…";
        activeAssistantIndex = -1;
        activeAssistantMessageId = "";

        if (sessionReady && agentProcess.running && processAgentId === currentAgentId)
            dispatchQueuedPrompt();
        else
            ensureConnection({
                kind: currentSessionId ? "load" : "new",
                sessionId: currentSessionId,
                cwd: currentChatCwd
            });
    }

    function standingInstructions(mode, force) {
        let prompt = [];
        const newSession = force || instructionSessionId !== currentSessionId;
        const home = Quickshell.env("HOME");
        if (mode && (newSession || instructionModeGuidance !== mode.guidance)) {
            let guidance = `Selected profile: ${mode.name}. This profile governs subsequent turns and supersedes earlier profile guidance. ${mode.guidance}`;
            if (!newSession && mode.id === "deep")
                guidance += " For ongoing work, carry forward the symptom, evidence and remaining uncertainty.";
            prompt.push({type: "text", text: guidance.replace(/@HOME@/g, home)});
        } else if (!mode && !newSession && instructionModeGuidance) {
            prompt.push({type: "text", text: "No Dweebo profile is selected. Earlier profile guidance no longer governs subsequent turns."});
        }
        if (newSession || deliveredSharedInstructionVersion !== sharedInstructionVersion)
            for (const instruction of Defaults.data.instructions)
                prompt.push({type: "text", text: instruction.replace(/@HOME@/g, home)});

        return prompt;
    }

    // The OpenCode ACP server takes no system-prompt append; its launch
    // command passes this text through scripts/opencode_launch.py, which
    // merges it into OpenCode's top-level `instructions` config key.
    function openCodeInstructions() {
        return [standingInstructionsIntro]
            .concat(standingInstructions(null, true).map(item => item.text || ""))
            .concat([openCodeWorkflow])
            .join("\n\n");
    }

    function compactForContextLimit() {
        if (!queuedPrompt || !sessionReady || !usesContextUsage)
            return;
        let summary = buildContextSummary();
        if (!summary)
            return;
        contextCompactionPending = false;
        contextCompactionSummary = summary;
        let queued = queuedPrompt;
        queuedPrompt = Object.assign({}, queued, {
            text: summary + "\n\n" + (queued.text || "")
        });
        // Hand the summary to a fresh server-side thread; the raw transcript
        // stays in currentChat and on disk for the record.
        currentSessionId = "";
        sessionReady = false;
        ensureConnection({kind: "new", cwd: currentChatCwd});
    }

    // ============================================
    // AUTO MODEL (opt-in, Claude Code and Codex)
    // ============================================

    function lastUserText() {
        for (let i = currentChat.length - 1; i >= 0; i--) {
            let message = currentChat[i];
            if (message && message.role === "user")
                return message.content || "";
        }
        return "";
    }

    function autoModelName(id, isCodex) {
        if (isCodex) {
            let preset = codexPresets.find(item => item.id === id);
            return preset ? (preset.name || id) : (id || "Custom Codex");
        }
        for (let i = 0; i < sessionModels.length; i++)
            if (sessionModels[i].modelId === id)
                return sessionModels[i].name || id;
        return id || "Agent default";
    }

    function autoModelMixLabel(key) {
        for (let i = 0; i < sessionModels.length; i++)
            if (sessionModels[i].modelId === key)
                return sessionModels[i].name || key;
        let preset = codexPresets.find(item => item.id === key);
        return preset ? (preset.name || key) : key;
    }

    function modelMixLine() {
        let parts = [];
        let keys = Object.keys(modelTurnCounts);
        for (let i = 0; i < keys.length; i++)
            parts.push(autoModelMixLabel(keys[i]) + "×" + modelTurnCounts[keys[i]]);
        return parts.length ? "Model mix this session: " + parts.join(" · ") : "";
    }

    function recordAutoModelDecision(id, isCodex, tier, reason) {
        autoModelDecision = autoModelName(id, isCodex) + " · " + reason;
        // Attach the decision to the user message so the chat can show it per turn.
        let chat = Array.from(currentChat);
        for (let i = chat.length - 1; i >= 0; i--) {
            if (chat[i] && chat[i].role === "user") {
                chat[i] = Object.assign({}, chat[i], {autoModel: {
                    modelId: isCodex ? "" : (id || ""),
                    presetId: isCodex ? (id || "") : "",
                    tier: tier,
                    reason: reason
                }});
                currentChat = chat;
                break;
            }
        }
    }

    function autoModelSwitchFailed(reason, redispatch) {
        // The auto-initiated switch failed: keep the turn going on the
        // current model and surface why.
        let isCodex = currentAgentId === "codex";
        let currentId = isCodex ? codexPreset : currentSessionModelId;
        autoModelSwitchPending = "";
        recordAutoModelDecision(currentId, isCodex, "", "auto switch failed: " + reason);
        pushSystemMessage("Auto model: staying on " + autoModelName(currentId, isCodex) + " — " + reason);
        if (redispatch) {
            if (queuedPrompt) dispatchQueuedPrompt();
            saveCurrentChat();
            bridgeDirty = true;
        }
    }

    function autoModelImageCount(attachments) {
        let list = attachments || [];
        let count = 0;
        for (let i = 0; i < list.length; i++)
            if (list[i] && list[i].base64) count++;
        return count;
    }

    // Returns false when a model switch was started and dispatch must wait for
    // its confirmation (which re-enters dispatchQueuedPrompt).
    function applyAutoModelPick() {
        let queued = queuedPrompt;
        if (!queued) return true;
        let isCodex = currentAgentId === "codex";
        let currentId = isCodex ? codexPreset : currentSessionModelId;
        let classification = AutoModel.classifyPrompt({
            text: queued.text || "",
            attachmentCount: (queued.attachments || []).length,
            imageCount: autoModelImageCount(queued.attachments),
            recentFailures: recentFailures,
            retry: lastFailedPromptText !== "" && (queued.text || "") === lastFailedPromptText
        });
        let pick = AutoModel.pickModel(classification.tier, isCodex ? "codex" : isOpenCode ? "opencode" : "claude",
            sessionModels, codexPresets, currentId);
        let targetId = isCodex ? pick.presetId : pick.modelId;
        if (targetId && targetId !== currentId && !switchingSessionModel) {
            // Mark the queued prompt first so the confirmation re-entry sends
            // instead of classifying again; one attempt per prompt.
            autoModelSwitchPending = targetId;
            queuedPrompt = Object.assign({}, queued, {autoModelAttemptedFor: targetId});
            if (isCodex) setCodexPreset(targetId, true);
            else setSessionModel(targetId, false);
            if (isCodex ? pendingCodexPreset !== null : pendingSessionModelId !== "") {
                recordAutoModelDecision(targetId, isCodex, classification.tier, pick.reason);
                return false;
            }
            autoModelSwitchFailed(modelSwitchError || codexPresetError
                || "the model switch could not start", false);
            return true;
        }
        recordAutoModelDecision(targetId || currentId, isCodex, classification.tier, pick.reason);
        return true;
    }

    function dispatchQueuedPrompt() {
        if (!queuedPrompt || !sessionReady) return;
        if (contextCompactionPending && usesContextUsage) {
            compactForContextLimit();
            return;
        }
        if (currentAgentId === "codex") {
            if (switchingCodexPreset) return;
            let preset = codexPresets.find(item => item.id === codexPreset);
            if (preset && !codexPresetMatches(preset)) {
                setCodexPreset(codexPreset, true);
                return;
            }
        }
        // Auto model: classify the queued prompt and switch tier before the
        // turn is sent. Never while a turn is actually running, and only one
        // attempt per queued prompt. With the switch off this is dead code.
        if (autoModel && !autoModelOverridden && autoModelSupported && !toolRunning
                && activePromptRequestId < 0 && !switchingSessionModel
                && queuedPrompt && queuedPrompt.autoModelAttemptedFor === undefined
                && !applyAutoModelPick())
            return;
        let queued = queuedPrompt;
        queuedPrompt = null;
        let prompt = [];

        let mode = codexPresets.find(item => item.id === codexPreset);
        // Small local models flail under the full standing-instructions block;
        // acp-bridge supplies a short system prompt for these backends instead.
        // Claude, Prompt Writer and OpenCode deliver standing context once per
        // session: Claude as a system-prompt append, Prompt Writer with its
        // workflow text, OpenCode through the launch instructions file.
        prompt = (currentAgentId.startsWith("free-") || currentAgentId === "ollama" || isClaude || isOpenCode || isPromptWriter) ? [] : standingInstructions(mode, false);
        // Codex ACP has no system-prompt append, so the codex-opencode
        // workflow rides with the standing preferences on every turn.
        if (isCodexOpenCode)
            prompt.push({type: "text", text: codexOpenCodeWorkflow});
        if (prompt.length > 0) {
            let preferences = prompt.map(item => item.text || "").join("\n\n");
            prompt = [{type: "text", text: "Standing preferences (context only, not the current task):\n"
                + preferences
                + "\nEnd of standing preferences. Apply only when relevant to the request below."}];
        }
        // Codex and DeepSeek have no system-prompt append, so the role rides with every turn.
        if (isPromptWriter && !isClaude)
            prompt.push({type: "text", text: promptWriterWorkflow});
        // Keep the actual task after any standing context.
        if (queued.text)
            prompt.push({
                type: "text",
                text: queued.text
            });

        let supportsImages = agentCapabilities && agentCapabilities.promptCapabilities
            && agentCapabilities.promptCapabilities.image === true;
        let attachments = queued.attachments || [];
        if (attachments.length > 0 && !supportsImages) {
            failActiveTurn(currentModel.name + " does not support image prompts. Select an agent with image support and try again.");
            return;
        }
        for (let i = 0; i < attachments.length; i++) {
            let attachment = attachments[i];
            if (supportsImages && attachment && attachment.base64) {
                prompt.push({
                    type: "image",
                    mimeType: attachment.mimeType || "image/png",
                    data: attachment.base64
                });
            }
        }
        activePromptRequestId = sendRequest("session/prompt", {
            sessionId: currentSessionId,
            prompt: prompt
        }, "prompt");
        if (activePromptRequestId < 0) {
            failActiveTurn("Connection lost before the message could be sent. Try again after reconnecting.");
            return;
        }
        // Count the model mix for every sent turn (auto on or off) so runs
        // can be compared; autoModelMix counts only auto turns.
        let mixKey = currentAgentId === "codex" ? codexPreset : (currentSessionModelId || "agent default");
        let counts = Object.assign({}, modelTurnCounts);
        counts[mixKey] = (counts[mixKey] || 0) + 1;
        modelTurnCounts = counts;
        if (autoModel && !autoModelOverridden) {
            let mix = Object.assign({}, autoModelMix);
            mix[mixKey] = (mix[mixKey] || 0) + 1;
            autoModelMix = mix;
        }
        instructionSessionId = currentSessionId;
        deliveredSharedInstructionVersion = sharedInstructionVersion;
        instructionModeGuidance = mode ? mode.guidance : "";
        saveCurrentChat();
        bridgeDirty = true;
        turnWatchdog.restart();
        statusText = "Thinking…";
    }

    function cancelGeneration(announce) {
        turnFailureHandled = true;
        flushAssistantText();
        turnWatchdog.stop();
        if (currentSessionId && agentProcess.running) {
            sendNotification("session/cancel", {
                sessionId: currentSessionId
            });
            if (activePromptRequestId >= 0) {
                sendNotification("$/cancel_request", {
                    id: activePromptRequestId
                });
            }
        }

        let questions = Array.from(questionRequests);
        for (let question of questions)
            answerQuestion(question.requestId, "cancel");
        activityLog = activityLog.map(entry => (entry.status === "in_progress" || entry.status === "pending")
            ? Object.assign({}, entry, {status: "stopped"}) : entry);
        taskPlan = taskPlan.map(entry => entry.status === "in_progress"
            ? Object.assign({}, entry, {status: "stopped"}) : entry);
        let permissionKeys = Object.keys(pendingPermissions);
        for (let i = 0; i < permissionKeys.length; i++) {
            let pending = pendingPermissions[permissionKeys[i]];
            sendResponse(pending.requestId, {
                outcome: {
                    outcome: "cancelled"
                }
            });
        }
        pendingPermissions = {};
        activePromptRequestId = -1;
        pendingCodexPreset = null;
        let remainingRpc = Object.assign({}, pendingRpc);
        for (let id of Object.keys(remainingRpc)) {
            if (remainingRpc[id].kind === "codex_preset") delete remainingRpc[id];
        }
        pendingRpc = remainingRpc;
        queuedPrompt = null;
        isLoading = false;
        agentTurnActive = false;
        toolRunning = false;
        taskOutcome = announce ? "Stopped" : "";
        outcomeFinding = announce ? "Stopped by you." : "";
        lastError = "";
        statusText = announce ? "Stopped" : "";

        let chat = Array.from(currentChat);
        for (let i = 0; i < chat.length; i++) {
            if (chat[i] && chat[i].functionPending === true) {
                chat[i] = Object.assign({}, chat[i], {
                    functionPending: false,
                    functionApproved: false,
                    toolStatus: "failed"
                });
            }
        }
        currentChat = chat;
        saveCurrentChat();
    }

    function createNewChat() {
        cancelGeneration(false);
        instructionSessionId = "";
        deliveredSharedInstructionVersion = 0;
        instructionModeGuidance = "";
        codexPreset = currentAgentId === "codex" ? "coding" : "";
        currentChat = [];
        taskPlan = [];
        taskPlanMarkdown = "";
        activityLog = [];
        currentChatId = String(Date.now()) + "-" + channelId;
        currentChatAgentId = currentAgentId;
        currentChatCwd = workingDirectory();
        currentSessionId = "";
        sessionReady = false;
        activeAssistantIndex = -1;
        activeAssistantMessageId = "";
        pendingPermissions = {};
        chatModelChanged();
        if (featureEnabled) {
            ensureConnection({
                kind: "new",
                cwd: currentChatCwd
            });
        }
    }

    function regenerateResponse(index) {
        if (waitingForCodexSignIn) return;
        // ACP agents own their conversation history, so continue the failed
        // user prompt in the same session instead of regenerating history.
        if (isBusy || !sessionReady || !currentSessionId || !agentProcess.running) {
            pushSystemMessage("Reconnect to the assistant before continuing this prompt.");
            return;
        }
        let chat = Array.from(currentChat);
        let userIndex = Math.min(index, chat.length - 1);
        while (userIndex >= 0 && chat[userIndex].role !== "user") userIndex--;
        if (userIndex < 0) {
            pushSystemMessage("Could not find the prompt to continue.");
            return;
        }
        let original = chat[userIndex];
        chat.splice(userIndex + 1);
        currentChat = chat;
        taskPlan = [];
        taskPlanMarkdown = "";
        activityLog = [];
        thoughtText = "";
        thoughtMessageId = "";
        queuedPrompt = { text: original.content || "", attachments: original.attachments || [] };
        isLoading = true;
        agentTurnActive = true;
        turnFailureHandled = false;
        taskOutcome = "";
        outcomeFinding = "";
        backendEvidence = "";
        lastError = "";
        statusText = "Continuing…";
        activeAssistantIndex = -1;
        activeAssistantMessageId = "";
        dispatchQueuedPrompt();
    }

    function updateMessage(index, newContent) {
        pushSystemMessage("ACP session history is agent-owned, so previous turns cannot be edited locally.");
    }

    // ============================================
    // CHAT PERSISTENCE
    // ============================================

    property string chatDir: Quickshell.env("HOME") + "/.local/share/rebos_shell/chats"
    property string pendingSavePath: ""
    property string pendingSaveData: ""

    FileView {
        id: chatFileView
        printErrors: false
        atomicWrites: true
    }

    function chatEnvelope() {
        return {
            version: 2,
            protocol: "acp",
            agentId: currentChatAgentId || currentAgentId,
            sessionId: currentSessionId,
            instructionSessionId: instructionSessionId,
            deliveredSharedInstructionVersion: deliveredSharedInstructionVersion,
            instructionModeGuidance: instructionModeGuidance,
            codexPreset: codexPreset,
            promptWriter: promptWriter,
            cwd: currentChatCwd || workingDirectory(),
            taskPlan: taskPlan,
            taskPlanMarkdown: taskPlanMarkdown,
            activityLog: activityLog,
            messages: currentChat
        };
    }

    function saveCurrentChat() {
        flushAssistantText();
        if (!currentChatId || currentChat.length === 0)
            return;
        pendingSavePath = chatDir + "/" + currentChatId + ".json";
        pendingSaveData = JSON.stringify(chatEnvelope(), null, 2);
        if (!ensureChatDirProcess.running) {
            ensureChatDirProcess.command = ["/usr/bin/mkdir", "-p", chatDir];
            ensureChatDirProcess.running = true;
        }
    }

    Process {
        id: ensureChatDirProcess
        onExited: exitCode => {
            if (exitCode !== 0 || !root.pendingSavePath)
                return;
            chatFileView.path = root.pendingSavePath;
            chatFileView.setText(root.pendingSaveData);
            root.pendingSavePath = "";
            root.pendingSaveData = "";
            root.reloadHistory();
        }
    }

    function deleteChat(id) {
        if (!id)
            return;
        if (id === currentChatId)
            createNewChat();
        deleteChatProcess.command = ["/usr/bin/rm", "-f", chatDir + "/" + id + ".json"];
        deleteChatProcess.running = true;
    }

    Process {
        id: deleteChatProcess
        onExited: root.reloadHistory()
    }

    function reloadHistory() {
        let pyScript = `import glob, json, os
chat_dir = ${JSON.stringify(chatDir)}
os.makedirs(chat_dir, exist_ok=True)
files = sorted(glob.glob(os.path.join(chat_dir, "*.json")), key=os.path.getmtime, reverse=True)
for path in files:
    chat_id = os.path.basename(path)[:-5]
    title = "New Chat"
    agent = ""
    try:
        with open(path, "r", encoding="utf-8") as handle:
            payload = json.load(handle)
        messages = payload if isinstance(payload, list) else payload.get("messages", [])
        agent = "" if isinstance(payload, list) else payload.get("agentId", "")
        for message in messages:
            if message.get("role") == "user":
                value = message.get("content", "").replace("\\n", " ").strip()
                title = value[:40] + ("..." if len(value) > 40 else "")
                break
    except Exception:
        pass
    print(json.dumps({"id": chat_id, "title": title, "agentId": agent}))
`;
        listHistoryProcess.command = ["python3", "-c", pyScript];
        listHistoryProcess.running = true;
    }

    Process {
        id: listHistoryProcess
        stdout: SplitParser {
            onRead: data => {
                try {
                    let item = JSON.parse(data);
                    root._historyBuffer.push({
                        id: item.id,
                        title: item.title || "New Chat",
                        agentId: item.agentId || "",
                        path: root.chatDir + "/" + item.id + ".json"
                    });
                } catch (e) {
                    console.warn("Failed to parse chat history entry: " + e);
                }
            }
        }
        onRunningChanged: {
            if (running)
                root._historyBuffer = [];
        }
        onExited: exitCode => {
            if (exitCode === 0) {
                root.chatHistory = root._historyBuffer.slice();
                root.historyModelChanged();
            }
        }
    }
    property var _historyBuffer: []

    function loadChat(id) {
        if (!id)
            return;
        cancelGeneration(false);
        loadChatProcess.targetId = id;
        loadChatProcess.command = ["/usr/bin/cat", chatDir + "/" + id + ".json"];
        loadChatProcess.running = true;
    }

    Process {
        id: loadChatProcess
        property string targetId: ""
        stdout: StdioCollector {
            id: loadChatStdout
        }
        onExited: exitCode => {
            if (exitCode !== 0)
                return;
            try {
                let payload = JSON.parse(loadChatStdout.text);
                let isLegacy = Array.isArray(payload);
                let agentId = isLegacy ? root.currentAgentId : (payload.agentId || root.currentAgentId);
                let legacyWriter = agentId === "claude-prompts";
                if (legacyWriter) agentId = "claude";
                let agent = root.findAgent(agentId) || root.currentModel;
                root.currentModel = agent;
                root.currentAgentId = agent.id;
                root.currentChatAgentId = agent.id;
                root.codexPreset = root.restoredCodexPreset(agent.id, payload.codexPreset);
                root.promptWriter = !isLegacy && (legacyWriter || payload.promptWriter === true);
                root.currentChat = isLegacy ? payload : (payload.messages || []);
                root.currentChatId = targetId;
                root.currentSessionId = isLegacy ? "" : (payload.sessionId || "");
                root.instructionSessionId = isLegacy ? "" : (payload.instructionSessionId || "");
                root.deliveredSharedInstructionVersion = isLegacy ? 0 : (payload.deliveredSharedInstructionVersion || 0);
                root.instructionModeGuidance = isLegacy ? "" : (payload.instructionModeGuidance || "");
                root.currentChatCwd = isLegacy ? root.workingDirectory() : (payload.cwd || root.workingDirectory());
                root.sessionReady = false;
                root.activeAssistantIndex = -1;
                root.activeAssistantMessageId = "";
                root.pendingPermissions = {};
                root.questionRequests = [];
                root.questionDrafts = {};
                root.questionErrors = {};
                root.taskPlan = payload.taskPlan || [];
                root.taskPlanMarkdown = payload.taskPlanMarkdown || "";
                root.activityLog = payload.activityLog || [];
                root.chatModelChanged();
                root.ensureConnection({
                    kind: root.currentSessionId ? "load" : "new",
                    sessionId: root.currentSessionId,
                    cwd: root.currentChatCwd
                });
            } catch (e) {
                root.pushSystemMessage("Failed to load chat: " + e);
            }
        }
    }

    // ============================================
    // INITIALIZATION
    // ============================================

    property bool bootstrapped: false

    Process {
        id: bridgeStopProcess
        command: ["python3", root.bridgeScript, "--stop", "--channel", root.channelId]
    }

    function shutdown() {
        if (planUsageProcess.running)
            planUsageProcess.running = false;
        flushAssistantText();
        refreshTimer.stop();
        bridgeReconnectTimer.stop();
        turnWatchdog.stop();
        restartPending = false;
        expectedProcessStop = true;
        pendingSessionAction = null;
        queuedPrompt = null;
        pendingPermissions = {};
        questionRequests = [];
        questionDrafts = {};
        questionErrors = {};
        activePromptRequestId = -1;
        isLoading = false;
        agentTurnActive = false;
        toolRunning = false;
        turnFailureHandled = true;
        taskOutcome = "Stopped";
        lastError = "";
        outcomeFinding = "The assistant was disabled intentionally.";
        statusText = "Assistant stopped";
        if (agentProcess.running) {
            // Explicitly disabling AI stops the backend. QML destruction only
            // closes the relay, so ordinary shell reloads keep work running.
            agentProcess.running = false;
        }
        bridgeAttached = false;
        bridgeStopProcess.running = true;
        if (ensureChatDirProcess.running)
            ensureChatDirProcess.running = false;
        if (deleteChatProcess.running)
            deleteChatProcess.running = false;
        if (listHistoryProcess.running)
            listHistoryProcess.running = false;
        if (loadChatProcess.running)
            loadChatProcess.running = false;
        resetConnectionState();
        bootstrapped = false;
    }

    function bootstrap() {
        if (!featureEnabled || bootstrapped)
            return;
        bootstrapped = true;
        refreshAgents();
        let preferred = preferredAgentId || StateService.get(
            "lastAiAgent",
            Config.ai && Config.ai.defaultAgent ? Config.ai.defaultAgent : "claude-opencode"
        );
        let agent = findAgent(preferred) || models[0];
        if (agent) {
            currentModel = agent;
            currentAgentId = agent.id;
        }
        reloadHistory();
        startAgentProcess();
    }

    Connections {
        target: StateService
        function onStateLoaded() {
            if (root.featureEnabled && !root.bootstrapped)
                root.bootstrap();
        }
    }

    Connections {
        target: Config
        function onAiReadyChanged() {
            if (root.featureEnabled) {
                root.refreshAgents();
                if (!root.bootstrapped)
                    root.bootstrap();
            }
        }
    }

    Connections {
        target: Config.ai
        function onEnabledChanged() {
            // Read the changed setting directly: featureEnabled's binding
            // may not have reevaluated when this signal handler runs.
            if (Config.ai.enabled && root.sessionEnabled && Config.aiReady)
                root.bootstrap();
            else
                root.shutdown();
        }
    }

    Component.onCompleted: {
        Qt.callLater(() => {
            if (root.featureEnabled && !root.bootstrapped)
                root.bootstrap();
        });
    }
}
