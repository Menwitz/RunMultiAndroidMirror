#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for file in *.sh scripts/*.sh tests/*.sh; do bash -n "$file"; done
swiftc -swift-version 5 Mac/Recovery.swift tests/main.swift -o "$tmp/check"
"$tmp/check" "$@"
python3 -B - <<'PY'
from scripts.check_devices import unsafe
assert unsafe("temp.txt", b"")
assert unsafe("notes", b"Found device: " + b"example")
assert unsafe("notes", b"abc" + b"\tdevice")
assert unsafe("notes", b"A" * 8 + b"1" * 6)
assert not unsafe("notes", b"adb -s \"$device\" shell")
print("Device checks passed")
PY
