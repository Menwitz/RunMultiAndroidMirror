#!/usr/bin/env python3
"""Check the Git index without printing any detected identifiers."""
from pathlib import PurePosixPath
import re
import subprocess
import sys

# Log filenames are blocked even if someone uses git add with force.
blocked = {"scrcpylog.txt", "currentlog.txt", "temp.txt", "templog.txt", "settings.json"}
patterns = [
    rb"(?im)^\s*found device:\s*\S+",
    rb"(?im)^\S+\t(?:device|unauthorized|offline)(?:\s|$)",
    rb"(?i)\b(?:adb|scrcpy)\s+-s\s+[\"']?[a-z0-9._:]{6,}",
    # Common hardware serials have 10 to 24 uppercase letters and digits.
    rb"\b(?=[A-Z0-9]*[0-9])(?=[A-Z0-9]*[A-Z])[A-Z0-9]{10,24}\b",
]


def unsafe(path, data):
    return PurePosixPath(path).name.lower() in blocked or (
        b"\0" not in data and any(re.search(pattern, data) for pattern in patterns)
    )


def git(*args):
    return subprocess.check_output(["git", *args])


if __name__ == "__main__":
    paths = git("ls-files", "-z") if "--all" in sys.argv else git(
        "diff", "--cached", "--name-only", "--diff-filter=ACMRT", "-z"
    )
    rejected = 0
    for raw in paths.split(b"\0"):
        if raw and unsafe(raw.decode(errors="replace"), git("show", b":" + raw)):
            rejected += 1
    if rejected:
        sys.exit(f"Blocked {rejected} file(s) containing device logs or possible identifiers. Review the Git index.")
