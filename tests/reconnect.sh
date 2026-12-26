#!/bin/bash
set -eu
script="$(cd "$(dirname "$0")/.." && pwd)/RunScrcpyForAllDevicesMac.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export PATH="$tmp:$PATH" trace="$tmp/trace"

# Simulate two drops, a startup race and an intentional close without touching USB.
cat > "$tmp/adb" <<'EOF'
#!/bin/bash
[[ "$*" == "-s Pixel wait-for-device" ]] || exit 9
echo wait >> "$trace"
EOF
cat > "$tmp/scrcpy" <<'EOF'
#!/bin/bash
[[ "$*" == "-s Pixel --always-on-top --disable-screensaver -w -S" ]] || exit 9
echo start >> "$trace"
read -r status || exit 9
exit "$status"
EOF
printf '#!/bin/bash\nexit 0\n' > "$tmp/sleep"
chmod +x "$tmp"/{adb,scrcpy,sleep}
bash "$script" --mirror Pixel <<< $'2\n2\n1\n0'
expected=$(printf 'wait\nstart\n%.0s' 1 2 3 4)
[[ $(cat "$trace") == "$expected" ]]

# Persistent setup errors must stop after the initial attempt and three retries.
: > "$trace"
status=0
bash "$script" --mirror Pixel <<< $'1\n1\n1\n1\n0' || status=$?
[[ $status == 1 && $(cat "$trace") == "$expected" ]]
echo "Reconnect tests passed."

# Exercise the launchd payload with a fake manager and no real background jobs.
export HOME="$tmp"
cat > "$tmp/adb" <<'EOF'
#!/bin/bash
if [[ "$*" == devices ]]; then
    printf 'Pixel\tdevice\nOther\toffline\n'
else
    [[ "$*" == "-s Pixel wait-for-device" ]] || exit 9
    echo wait >> "$trace"
fi
EOF
cat > "$tmp/launchctl" <<'EOF'
#!/bin/bash
case "$1" in
    list)
        [[ -f "$HOME/job" ]] || exit 1
        printf '123 0 %s\n' "$(cat "$HOME/job")"
        ;;
    submit)
        echo "$3" > "$HOME/job"
        while [[ "$1" != -- ]]; do shift; done
        shift
        "$@" <<< 0
        ;;
    remove)
        [[ "$2" == "$(cat "$HOME/job")" ]] || exit 9
        rm "$HOME/job"
        ;;
esac
EOF
chmod +x "$tmp/launchctl"
: > "$trace"
bash "$script"
[[ ! -e "$tmp/job" && $(cat "$trace") == $'wait\nstart' ]]
echo local.RunMultiAndroidMirror.test > "$tmp/job"
bash "$script"
[[ $(cat "$trace") == $'wait\nstart' ]]
bash "$script" --stop
[[ ! -e "$tmp/job" ]]
echo "Background tests passed."

# Send real ADB framing, including an empty snapshot. The fake mirror exits
# immediately, so duplicate launches caused by unrelated changes are visible.
cat > "$tmp/adb" <<'EOF'
#!/bin/bash
snapshot() { printf '%04x%s' "${#1}" "$1"; }
if [[ "$*" == "track-devices -l" ]]; then
    a=$'Pixel device usb:A transport_id:1\n'
    b=$'Other device usb:B transport_id:11\n'
    ignored=$'emulator-5554 device transport_id:3\nhost:5555 device transport_id:4\nThird offline usb:C transport_id:5\n'
    snapshot ""
    snapshot "$ignored"$'Other unauthorized usb:B transport_id:11\n'
    snapshot "$a$b$ignored"
    snapshot "$b$a"
    snapshot "$b"
    snapshot "$b${a%1*}"$'12\n'
    snapshot ""
    snapshot "$b"
else
    [[ "$1" == -s && "$3" == wait-for-device ]] || exit 9
fi
EOF
cat > "$tmp/scrcpy" <<'EOF'
#!/bin/bash
echo "$2" >> "$trace"
EOF
: > "$trace"
bash "$script" --watch
[[ $(cat "$trace") == $'Pixel\nOther\nPixel\nOther' ]]
echo "USB watch tests passed."
