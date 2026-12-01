.pragma library

// Pure helpers for the opt-in per-backend "Auto model" mode.
// classifyPrompt and pickModel have no side effects: the same input always
// yields the same output and the input object is never mutated. No session,
// model or config access belongs in this file.

var AUTO_TIERS = {
    light: "Short, simple prompts",
    standard: "Normal coding prompts",
    heavy: "Root-cause, architecture, security or long prompts"
};

// First match wins; the label is surfaced in the decision reason.
var HEAVY_KEYWORDS = [
    {pattern: /root\s*cause/i, label: "root cause"},
    {pattern: /debug.*why/i, label: "debug why"},
    {pattern: /race\s+condition/i, label: "race condition"},
    {pattern: /deadlock/i, label: "deadlock"},
    {pattern: /architecture/i, label: "architecture"},
    {pattern: /design\s+(the|a)\s+system/i, label: "design a system"},
    {pattern: /refactor\s+across/i, label: "refactor across"},
    {pattern: /multi[-\s]?file/i, label: "multi-file"},
    {pattern: /security\s+(review|audit)/i, label: "security review"},
    {pattern: /vulnerab/i, label: "vulnerability"},
    {pattern: /threat\s+model/i, label: "threat model"},
    {pattern: /migrate/i, label: "migrate"}
];

// Fallback order when a tier's model or preset is unavailable.
var TIER_ORDER = {
    light: ["light", "standard", "heavy"],
    standard: ["standard", "heavy", "light"],
    heavy: ["heavy", "standard", "light"]
};

var CLAUDE_MODEL_KEYS = {light: "haiku", standard: "sonnet", heavy: "opus"};

// OpenCode model ids are provider-prefixed (opencode-go/glm-5.3); the tier key
// must match the part after the last "/" exactly, so "glm-5.3" never grabs
// "glm-5.3-flash".
var OPENCODE_MODEL_KEYS = {light: "qwen3.8-flash", standard: "glm-5.3", heavy: "kimi-k3.1-pro"};

// Candidate preset specs per tier, most preferred first. "partial" allows a
// substring id match (light -> light_coding); plain ids match exactly so a
// missing "coding" never grabs light_coding, and the name is always tried last.
var CODEX_PRESET_KEYS = {
    light: [{id: "quick"}, {id: "light", partial: true}],
    standard: [{id: "coding"}, {id: "do"}],
    heavy: [{id: "deep"}]
};

// Work that edits or runs code is never "simple": a short request to add a
// flag or fix a test still belongs on the normal coding tier.
var CODING_WORK = /\b(add|implement|build|create|write|fix|change|update|modify|remove|delete|rename|patch|install|deploy|debug|refactor|commit)\b|`[^`]+`|\.(py|js|ts|qml|json|sh|rs|go|c|cpp|h|md|toml|ya?ml)\b|\w\/\w/i;

function countFilePaths(text) {
    let matches = text.match(/[\w.\-]+(?:\/[\w.\-]+)+/g);
    return matches ? matches.length : 0;
}

function classifyPrompt(input) {
    let data = input || {};
    let text = typeof data.text === "string" ? data.text : "";
    let attachmentCount = data.attachmentCount || 0;
    let imageCount = data.imageCount || 0;
    let recentFailures = data.recentFailures || 0;
    let retry = !!data.retry;

    for (let i = 0; i < HEAVY_KEYWORDS.length; i++) {
        if (HEAVY_KEYWORDS[i].pattern.test(text))
            return {tier: "heavy", reason: "matched " + HEAVY_KEYWORDS[i].label};
    }
    if (recentFailures >= 2)
        return {tier: "heavy", reason: recentFailures + " recent failed turns"};
    if (retry)
        return {tier: "heavy", reason: "retry after a failed turn"};
    if (text.length > 1500)
        return {tier: "heavy", reason: "long prompt (" + text.length + " chars)"};
    if (text.length > 600 && text.indexOf("```") >= 0 && countFilePaths(text) >= 3)
        return {tier: "heavy", reason: "long prompt with code and 3+ file paths"};

    if (text.trim().length > 0 && text.length <= 160 && text.indexOf("```") < 0
            && attachmentCount === 0 && imageCount === 0 && recentFailures === 0
            && !CODING_WORK.test(text))
        return {tier: "light", reason: "short simple prompt"};

    if (text.trim().length === 0)
        return {tier: "standard", reason: "empty prompt treated as normal coding"};
    return {tier: "standard", reason: "normal coding prompt"};
}

function findClaudeModel(sessionModels, key) {
    let list = sessionModels || [];
    for (let i = 0; i < list.length; i++) {
        let entry = list[i] || {};
        let id = String(entry.modelId || "").toLowerCase();
        let name = String(entry.name || "").toLowerCase();
        if (id.indexOf(key) >= 0 || name.indexOf(key) >= 0)
            return entry;
    }
    return null;
}

function findOpenCodeModel(sessionModels, key) {
    let list = sessionModels || [];
    for (let i = 0; i < list.length; i++) {
        let id = String((list[i] || {}).modelId || "").toLowerCase();
        let suffix = id.indexOf("/") >= 0 ? id.slice(id.lastIndexOf("/") + 1) : id;
        if (suffix === String(key || "").toLowerCase())
            return list[i];
    }
    return null;
}

function findCodexPreset(codexProfiles, specs) {
    let list = codexProfiles || [];
    for (let s = 0; s < specs.length; s++) {
        let spec = specs[s];
        let key = String(spec.id || "").toLowerCase();
        if (key === "")
            continue;
        for (let i = 0; i < list.length; i++) {
            if (String((list[i] || {}).id || "").toLowerCase() === key)
                return list[i];
        }
        if (spec.partial) {
            for (let i = 0; i < list.length; i++) {
                if (String((list[i] || {}).id || "").toLowerCase().indexOf(key) >= 0)
                    return list[i];
            }
        }
        for (let i = 0; i < list.length; i++) {
            if (String((list[i] || {}).name || "").toLowerCase().indexOf(key) >= 0)
                return list[i];
        }
    }
    return null;
}

function tierResult(kind, requested, candidate, id, displayName, currentModelId) {
    let fellBack = candidate !== requested;
    let reason = fellBack
        ? "tier " + requested + " model missing, using " + displayName + " (" + candidate + ")"
        : "tier " + requested + " -> " + displayName;
    let current = String(currentModelId || "");
    if (current !== "" && current === String(id))
        reason += " (already active)";
    return {
        modelId: kind === "codex" ? null : id,
        presetId: kind === "codex" ? id : null,
        tierUsed: candidate,
        fellBack: fellBack,
        reason: reason
    };
}

function pickModel(tier, agentKind, sessionModels, codexProfiles, currentModelId) {
    if (!TIER_ORDER[tier])
        return {modelId: null, presetId: null, tierUsed: String(tier || ""),
                fellBack: false, reason: "unknown tier '" + tier + "'"};
    let order = TIER_ORDER[tier];
    let kind = agentKind === "codex" ? "codex" : agentKind === "opencode" ? "opencode" : "claude";
    for (let i = 0; i < order.length; i++) {
        let candidate = order[i];
        if (kind === "codex") {
            let preset = findCodexPreset(codexProfiles, CODEX_PRESET_KEYS[candidate]);
            if (preset)
                return tierResult(kind, tier, candidate, preset.id,
                                  preset.name || preset.id, currentModelId);
        } else if (kind === "opencode") {
            let model = findOpenCodeModel(sessionModels, OPENCODE_MODEL_KEYS[candidate]);
            if (model)
                return tierResult(kind, tier, candidate, model.modelId,
                                  model.name || model.modelId, currentModelId);
        } else {
            let model = findClaudeModel(sessionModels, CLAUDE_MODEL_KEYS[candidate]);
            if (model)
                return tierResult(kind, tier, candidate, model.modelId,
                                  model.name || model.modelId, currentModelId);
        }
    }
    return {modelId: null, presetId: null, tierUsed: tier, fellBack: false,
            reason: "no " + (kind === "codex" ? "codex preset" : "session model")
                + " for tier '" + tier + "'"};
}
