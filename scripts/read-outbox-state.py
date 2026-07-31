#!/usr/bin/env python3
"""Print the newest owed week's outbox state from an app defaults plist (0056).

Used by verify-weekly-review.sh, which needs to assert on what the app actually
concluded rather than on what it happened to log. `simctl launch --console-pty`
is not a reliable transcript of os_log, and the outbox record IS the assertion:
`produced`, `silent`, `open`, or `failed`.

A separate file rather than an inline heredoc because the script already nests
one, and two levels of heredoc inside a shell function is a way to spend an hour
on quoting.
"""
import json
import plistlib
import sys


def main() -> int:
    with open(sys.argv[1], "rb") as handle:
        defaults = plistlib.load(handle)
    raw = defaults.get("wrapped.outbox")
    if not raw:
        print("")
        return 0
    records = json.loads(bytes(raw))
    if not records:
        print("")
        return 0
    newest = max(records, key=lambda row: row["weekEnding"])
    print(newest["state"])
    return 0


if __name__ == "__main__":
    sys.exit(main())
