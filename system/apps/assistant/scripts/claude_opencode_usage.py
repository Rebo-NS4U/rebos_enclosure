#!/usr/bin/env python3
"""Collect usage for the Claude + OpenCode backend without running inference.

Sources (all local CLIs; this helper never reads credential files):
- `claude -p /usage`: Claude subscription windows. Claude Code answers this
  command locally (0 tokens).
- `opencode api experimental.usage.limits`: OpenCode Go 5-hour, weekly and
  monthly allowance.
- `opencode api experimental.session.stats`: OpenCode steps and tokens per
  model for today and the last 7 days.
- ~/.config/opencode/opencode.json: which model each OpenCode mode uses.

Pass --opencode for the plain OpenCode backend: the OpenCode Go allowance,
OpenCode session stats and the configured mode models are collected; Claude
Code is not queried. Prints one JSON object. Results are cached briefly so
the sidebar's periodic refresh does not start Claude Code every minute; pass
--fresh to bypass.
"""

import concurrent.futures
import datetime
import json
import os
import re
import shutil
import subprocess
import sys
import time

CACHE_SECONDS = 180
MODES = ("executor", "ui", "quick", "research")
ROUTES = ("hard-step", "design-step")
SPECIAL = {"glm": "GLM", "gpt": "GPT", "minimax": "MiniMax", "deepseek": "DeepSeek",
           "qwen": "Qwen", "kimi": "Kimi", "mimo": "MiMo", "grok": "Grok", "gemini": "Gemini",
           "claude": "Claude", "longcat": "LongCat"}


def cache_path(opencode_only=False):
    base = os.environ.get("XDG_RUNTIME_DIR") or "/tmp"
    name = "dweebo-opencode-usage.json" if opencode_only else "dweebo-claude-opencode-usage.json"
    return os.path.join(base, name)


def model_name(model_id):
    """'opencode-go/kimi-k2.7-code#default' -> 'Kimi K2.7 Code'."""
    base = str(model_id or "").split("/")[-1].split("#")[0]
    if not base:
        return ""
    parts = base.split("-")
    if parts[0] in ("glm", "gpt") and len(parts) > 1:
        parts = [SPECIAL[parts[0]] + "-" + parts[1]] + parts[2:]
    words = []
    for part in parts:
        if part in SPECIAL:
            words.append(SPECIAL[part])
        elif re.fullmatch(r"[a-z]\d[\w.]*", part):
            words.append(part.upper())
        elif part[:1].isalpha() and not part[:1].isupper():
            words.append(part[:1].upper() + part[1:])
        else:
            words.append(part)
    return " ".join(words)


def run(command, timeout):
    # The app can launch with a PATH that lacks ~/.local/bin, where claude lives.
    extra = os.pathsep.join([os.path.expanduser("~/.local/bin"), os.path.expanduser("~/.npm-global/bin"), "/usr/local/bin"])
    env = dict(os.environ, PATH=os.environ.get("PATH", "") + os.pathsep + extra)
    command = [shutil.which(command[0], path=env["PATH"]) or command[0]] + command[1:]
    result = subprocess.run(command, capture_output=True, text=True, timeout=timeout, env=env,
                            cwd=os.environ.get("XDG_RUNTIME_DIR") or "/tmp",
                            stdin=subprocess.DEVNULL)
    if result.returncode != 0:
        raise RuntimeError((result.stderr or result.stdout).strip().splitlines()[-1:] or ["failed"])
    return result.stdout


def claude_usage():
    out = run(["claude", "-p", "/usage", "--output-format", "json", "--no-session-persistence"], 45)
    text = json.loads(out).get("result", "")
    windows = []
    for match in re.finditer(r"^(Current [^:\n]+):\s*(\d+(?:\.\d+)?)% used(?:\s*·\s*resets ([^\n]+))?", text, re.M):
        label = match.group(1).replace("Current session", "5-hour session").replace("Current week", "Weekly")
        windows.append({"label": label, "usedPercent": float(match.group(2)), "resets": (match.group(3) or "").strip()})
    plan = "subscription" if "subscription" in text.lower() else ("API key" if "api" in text.lower() else "")
    tips = [line.strip() for line in text.split("Last 24h", 1)[-1].splitlines()[1:4]
            if re.match(r"\s*\d+%\s", line)] if "Last 24h" in text else []
    requests = re.search(r"Last 24h · (\d+) requests · (\d+) sessions", text)
    return {"plan": plan, "windows": windows, "tips": tips,
            "requests24h": int(requests.group(1)) if requests else None,
            "sessions24h": int(requests.group(2)) if requests else None}


def opencode_limits():
    data = json.loads(run(["opencode", "api", "experimental.usage.limits"], 30)).get("data", {})
    go = data.get("go") or {}
    windows = []
    for key, label in (("rolling", "5-hour"), ("weekly", "Weekly"), ("monthly", "Monthly")):
        window = go.get(key)
        if isinstance(window, dict):
            windows.append({"label": label, "usedPercent": window.get("percent", 0),
                            "limited": bool(window.get("limited")), "resetsAt": window.get("resetsAt")})
    return {"windows": windows}


def opencode_stats(since_ms):
    data = json.loads(run(["opencode", "api", "experimental.session.stats",
                           "--param", f"from={since_ms}", "--param", "tools=summary"], 30)).get("data", {})
    models = {}
    for entry in data.get("models", []):
        model = entry.get("model") or {}
        key = f"{model.get('providerID', '')}/{model.get('id', '')}"
        tokens = entry.get("tokens") or {}
        slot = models.setdefault(key, {"id": key, "name": model_name(key), "steps": 0,
                                       "input": 0, "output": 0, "reasoning": 0, "cacheRead": 0})
        slot["steps"] += entry.get("steps", 0)
        slot["input"] += tokens.get("input", 0)
        slot["output"] += tokens.get("output", 0)
        slot["reasoning"] += tokens.get("reasoning", 0)
        slot["cacheRead"] += (tokens.get("cache") or {}).get("read", 0)
    tokens = data.get("tokens") or {}
    tools = ((data.get("tools") or {}).get("totals")) or {}
    return {"sessions": data.get("sessions", 0), "steps": data.get("steps", 0),
            "input": tokens.get("input", 0), "output": tokens.get("output", 0),
            "reasoning": tokens.get("reasoning", 0), "cacheRead": (tokens.get("cache") or {}).get("read", 0),
            "toolCalls": tools.get("calls", 0), "toolFailures": tools.get("failed", 0),
            "models": sorted(models.values(), key=lambda item: -item["steps"])}


def opencode_modes():
    path = os.path.expanduser("~/.config/opencode/opencode.json")
    with open(path) as handle:
        config = json.load(handle)
    agents = config.get("agents") or config.get("agent") or {}
    default = config.get("model", "")
    modes = {}
    for name in MODES + ROUTES:
        agent = agents.get(name)
        if not isinstance(agent, dict) or agent.get("disabled") or agent.get("disable"):
            continue
        model = agent.get("model") or default
        if isinstance(model, dict):
            model = f"{model.get('providerID', '')}/{model.get('model', '')}"
        modes[name] = {"model": model, "name": model_name(model)}
    return modes


def collect(opencode_only=False):
    today = datetime.datetime.now().replace(hour=0, minute=0, second=0, microsecond=0)
    week = today - datetime.timedelta(days=6)
    jobs = {
        "opencode": (opencode_limits,),
        "today": (opencode_stats, int(today.timestamp() * 1000)),
        "week": (opencode_stats, int(week.timestamp() * 1000)),
    }
    if not opencode_only:
        # The pure OpenCode backend never queries Claude Code.
        jobs["claude"] = (claude_usage,)
    # Both OpenCode backends show mode models in the mode chip and usage details.
    jobs["modes"] = (opencode_modes,)
    result = {"kind": "opencode" if opencode_only else "claude-opencode",
              "checkedAt": int(time.time()), "errors": {}}
    with concurrent.futures.ThreadPoolExecutor(len(jobs)) as pool:
        futures = {key: pool.submit(job[0], *job[1:]) for key, job in jobs.items()}
        for key, future in futures.items():
            try:
                result[key] = future.result()
            except FileNotFoundError:
                result["errors"][key] = "not installed"
            except Exception as error:  # Report the source as unavailable, never a traceback.
                message = str(error).strip("[]'\" ") or type(error).__name__
                result["errors"][key] = message[:160]
    return result


def main():
    arguments = sys.argv[1:]
    fresh = "--fresh" in arguments
    opencode_only = "--opencode" in arguments
    path = cache_path(opencode_only)
    if not fresh:
        try:
            if time.time() - os.path.getmtime(path) < CACHE_SECONDS:
                with open(path) as handle:
                    print(handle.read())
                return
        except (OSError, ValueError):
            pass
    output = json.dumps(collect(opencode_only))
    try:
        temporary = path + ".tmp"
        with open(os.open(temporary, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as handle:
            handle.write(output)
        os.replace(temporary, path)
    except OSError:
        pass
    print(output)


if __name__ == "__main__":
    main()
