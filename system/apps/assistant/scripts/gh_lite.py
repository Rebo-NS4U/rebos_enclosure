#!/usr/bin/env python3
"""Token-lean GitHub helper for the Claude and OpenCode backends.

Wraps the gh CLI and prints terse one-line-per-item text instead of raw JSON
or paged tables. Read commands never print more than --limit rows or --chars
characters. Write commands (comment, pr-create) only run when named; nothing
here pushes, force-pushes or changes credentials.

Usage: gh_lite.py <command> [args] [--repo OWNER/NAME] [--limit N] [--chars N]
  status                   branch, remote, ahead/behind, dirty count, open PR
  issues [--state S]       open issues: #n title [labels]
  issue N                  one issue: title, state, trimmed body
  prs [--state S]          pull requests: #n title (branch) state
  pr N                     one PR: title, state, checks summary, trimmed body
  checks [REF]             failing/pending checks only, with run ids
  log RUN_ID               last lines of a failed run's log
  comment N TEXT           comment on an issue or PR
  pr-create TITLE [--body TEXT] [--base B]   open a PR for the current branch
"""

import json
import re
import subprocess
import sys

LIMIT = 15
CHARS = 1500
TIMEOUT = 60


def run(args, check=True):
    try:
        done = subprocess.run(args, capture_output=True, text=True, timeout=TIMEOUT)
    except FileNotFoundError:
        raise SystemExit("error: " + args[0] + " not installed")
    except subprocess.TimeoutExpired:
        raise SystemExit("error: timed out: " + " ".join(args[:3]))
    if check and done.returncode:
        message = (done.stderr or done.stdout).strip().splitlines()
        raise SystemExit("error: " + (message[-1] if message else "exit %d" % done.returncode))
    return done.stdout.strip()


def gh_json(args, fields):
    return json.loads(run(["gh"] + args + ["--json", fields]) or "[]")


def trim(text, chars):
    text = re.sub(r"<!--.*?-->", "", text or "", flags=re.S)
    text = re.sub(r"\n{2,}", "\n", text).strip()
    return text if len(text) <= chars else text[:chars].rstrip() + " …[+%d chars]" % (len(text) - chars)


def labels(item):
    names = [label["name"] for label in item.get("labels", [])]
    return " [" + ",".join(names) + "]" if names else ""


def cmd_status(opts, rest):
    branch = run(["git", "rev-parse", "--abbrev-ref", "HEAD"])
    remote = run(["git", "remote", "get-url", "origin"], check=False) or "none"
    dirty = len(run(["git", "status", "--porcelain"]).splitlines())
    counts = run(["git", "rev-list", "--left-right", "--count", "@{u}...HEAD"], check=False)
    behind, ahead = (counts.split() + ["?", "?"])[:2] if counts else ("-", "-")
    print("%s @ %s  ahead %s behind %s  dirty %d" % (branch, remote, ahead, behind, dirty))
    prs = json.loads(run(["gh", "pr", "list", "--head", branch, "--json", "number,title,state"] + opts["repo"],
                         check=False) or "[]")
    for pr in prs[:3]:
        print("PR #%d %s (%s)" % (pr["number"], pr["title"], pr["state"]))


def cmd_issues(opts, rest):
    rows = gh_json(["issue", "list", "--state", opts["state"], "--limit", str(opts["limit"])] + opts["repo"],
                   "number,title,labels")
    for item in rows:
        print("#%d %s%s" % (item["number"], item["title"], labels(item)))
    if not rows:
        print("none")


def cmd_issue(opts, rest):
    item = json.loads(run(["gh", "issue", "view", need(rest, "issue number"), "--json",
                           "number,title,state,labels,body"] + opts["repo"]))
    print("#%d %s (%s)%s" % (item["number"], item["title"], item["state"], labels(item)))
    print(trim(item["body"], opts["chars"]))


def cmd_prs(opts, rest):
    rows = gh_json(["pr", "list", "--state", opts["state"], "--limit", str(opts["limit"])] + opts["repo"],
                   "number,title,headRefName,isDraft")
    for item in rows:
        print("#%d %s (%s)%s" % (item["number"], item["title"], item["headRefName"],
                                 " draft" if item["isDraft"] else ""))
    if not rows:
        print("none")


def check_summary(rows):
    buckets = {}
    for row in rows:
        buckets.setdefault(row.get("bucket", "?"), []).append(row)
    return ", ".join("%d %s" % (len(value), key) for key, value in sorted(buckets.items())) or "no checks"


def cmd_pr(opts, rest):
    number = need(rest, "PR number")
    item = json.loads(run(["gh", "pr", "view", number, "--json",
                           "number,title,state,headRefName,baseRefName,mergeable,body"] + opts["repo"]))
    print("#%d %s (%s) %s -> %s mergeable=%s" % (item["number"], item["title"], item["state"],
                                                 item["headRefName"], item["baseRefName"], item["mergeable"]))
    rows = json.loads(run(["gh", "pr", "checks", number, "--json", "name,bucket"] + opts["repo"],
                          check=False) or "[]")
    print("checks: " + check_summary(rows))
    print(trim(item["body"], opts["chars"]))


def cmd_checks(opts, rest):
    target = ["pr", "checks"] + rest[:1] if rest else ["pr", "checks"]
    rows = json.loads(run(["gh"] + target + ["--json", "name,bucket,link"] + opts["repo"], check=False) or "[]")
    shown = [row for row in rows if row.get("bucket") in ("fail", "pending", "cancel")]
    for row in shown[:opts["limit"]]:
        match = re.search(r"/runs/(\d+)", row.get("link", ""))
        print("%s %s run=%s" % (row["bucket"], row["name"], match.group(1) if match else "-"))
    print("summary: " + check_summary(rows))


def cmd_log(opts, rest):
    text = run(["gh", "run", "view", need(rest, "run id"), "--log-failed"] + opts["repo"])
    lines = text.splitlines()
    print("\n".join(line.split("\t", 2)[-1] for line in lines[-opts["limit"] * 3:]))


def cmd_comment(opts, rest):
    number = need(rest, "number")
    body = " ".join(rest[1:]).strip()
    if not body:
        raise SystemExit("error: comment text required")
    print(run(["gh", "issue", "comment", number, "--body", body] + opts["repo"]))


def cmd_pr_create(opts, rest):
    title = need(rest, "title")
    args = ["gh", "pr", "create", "--title", title, "--body", opts["body"]] + opts["repo"]
    if opts["base"]:
        args += ["--base", opts["base"]]
    print(run(args))


def need(rest, what):
    if not rest:
        raise SystemExit("error: " + what + " required")
    return rest[0]


COMMANDS = {"status": cmd_status, "issues": cmd_issues, "issue": cmd_issue, "prs": cmd_prs,
            "pr": cmd_pr, "checks": cmd_checks, "log": cmd_log, "comment": cmd_comment,
            "pr-create": cmd_pr_create}


def parse(argv):
    opts = {"repo": [], "state": "open", "limit": LIMIT, "chars": CHARS, "body": "", "base": ""}
    rest = []
    flags = {"--repo": "repo", "--state": "state", "--limit": "limit", "--chars": "chars",
             "--body": "body", "--base": "base"}
    index = 0
    while index < len(argv):
        arg = argv[index]
        if arg in flags:
            if index + 1 >= len(argv):
                raise SystemExit("error: " + arg + " needs a value")
            value = argv[index + 1]
            key = flags[arg]
            if key in ("limit", "chars"):
                if not value.isdigit():
                    raise SystemExit("error: " + arg + " needs a number")
                value = int(value)
            opts[key] = ["--repo", value] if key == "repo" else value
            index += 2
        else:
            rest.append(arg)
            index += 1
    return opts, rest


def main(argv):
    if not argv or argv[0] in ("-h", "--help") or argv[0] not in COMMANDS:
        print(__doc__.strip())
        return 0 if not argv or argv[0] in ("-h", "--help") else 2
    opts, rest = parse(argv[1:])
    COMMANDS[argv[0]](opts, rest)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
