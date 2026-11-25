#!/usr/bin/env python3
"""Read the DeepSeek account balance for the assistant.

Prints one JSON object. Only balance figures leave the helper; the API key is
read from the environment or its private file and is never printed.
"""

import argparse
import json
import os
import time
import urllib.error
import urllib.request

DEFAULT_URL = "https://api.deepseek.com/user/balance"
KEY_FILE = os.path.join(".config", "dweebo", "deepseek-api-key")


def api_key():
    key = os.environ.get("DEEPSEEK_API_KEY", "").strip()
    if key:
        return key
    try:
        with open(os.path.join(os.path.expanduser("~"), KEY_FILE), encoding="utf-8") as stream:
            return stream.read().strip()
    except OSError:
        return ""


def read_balance(url, key):
    request = urllib.request.Request(url, headers={
        "Authorization": "Bearer " + key,
        "Accept": "application/json",
    })
    with urllib.request.urlopen(request, timeout=15) as response:
        return json.load(response)


def balance_result(url):
    key = api_key()
    if not key:
        return {"ok": False, "error": "No DeepSeek API key found"}
    try:
        payload = read_balance(url, key)
    except urllib.error.HTTPError as error:
        return {"ok": False, "error": "DeepSeek returned HTTP " + str(error.code)}
    except (OSError, ValueError):
        return {"ok": False, "error": "Could not read the DeepSeek balance"}
    balances = []
    for info in payload.get("balance_infos") or []:
        if not isinstance(info, dict):
            continue
        balances.append({
            "currency": str(info.get("currency") or ""),
            "total": str(info.get("total_balance") or ""),
            "granted": str(info.get("granted_balance") or ""),
            "toppedUp": str(info.get("topped_up_balance") or ""),
        })
    if not balances:
        return {"ok": False, "error": "DeepSeek returned no balance information"}
    return {
        "ok": True,
        "available": bool(payload.get("is_available")),
        "balances": balances,
        "checkedAt": int(time.time()),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--url", default=DEFAULT_URL, help="Balance endpoint override for tests")
    args = parser.parse_args()
    print(json.dumps(balance_result(args.url)))


if __name__ == "__main__":
    main()
