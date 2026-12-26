#!/bin/bash
set -u

mirror() {
    local serial=$1 status retries=0
    trap 'exit 130' INT
    while true; do
        # A transport ID changes after USB reconnects. The serial stays the same.
        printf 'Waiting for %s.\n' "$serial"
        adb -s "$serial" wait-for-device || return 1
        scrcpy -s "$serial" --always-on-top --disable-screensaver -w -S
        status=$?
        case "$status" in
            0) return 0 ;; # Closing the window ends this session.
            2) retries=0 ;;
            1)
                # ADB can report the phone ready before scrcpy can start.
                if (( retries >= 3 )); then
                    echo "Could not start scrcpy for $serial after three retries." >&2
                    return 1
                fi
                retries=$((retries + 1))
                ;;
            *) return "$status" ;;
        esac
        echo "Reconnecting to $serial..."
        sleep 2 || return 1
    done
}

if [[ ${1:-} == --mirror && $# == 2 ]]; then
    mirror "$2"
    exit $?
fi

prefix=local.RunMultiAndroidMirror.
if [[ ${1:-} == --stop ]]; then
    # Include disconnected phones still waiting in adb.
    jobs=$(launchctl list) || exit 1
    while read -r pid status label; do
        [[ "$label" == "$prefix"* ]] || continue
        launchctl remove "$label" || exit 1
    done <<< "$jobs"
    exit 0
fi

command -v scrcpy >/dev/null || { echo "Install scrcpy first." >&2; exit 1; }
logdir="$HOME/Library/Logs/RunMultiAndroidMirror"
mkdir -p "$logdir" || exit 1
start_mirror() {
    local serial=$1 key label log
    # Hash the serial so network addresses also produce safe job and file names.
    key=$(printf '%s' "$serial" | shasum -a 256) || return 1
    label="$prefix${key%% *}"
    log="$logdir/$label.log"
    if launchctl list "$label" >/dev/null 2>&1; then
        echo "Already mirroring or waiting for $serial."
        return 0
    fi

    # Submit a session job. Passing the function avoids background access to
    # Documents, and the serial is a positional argument, never shell code.
    # Remove the job on exit so launchd cannot relaunch a closed mirror.
    launchctl submit -l "$label" -o "$log" -e "$log" -- /usr/bin/env \
        "PATH=$PATH" /bin/bash -c "$(declare -f mirror)
        trap 'launchctl remove \"\$2\"' EXIT
        mirror \"\$1\"" mirror "$serial" "$label" || return 1
    echo "Started background session for $serial. Log: $log"
}

watch_usb() {
    # Each ADB snapshot starts with four hex digits giving its byte count.
    # An empty snapshot means all devices disconnected. Count bytes, not glyphs.
    local LC_ALL=C header left line serial state details id
    local previous=" " current
    while IFS= read -r -n 4 header; do
        [[ $header =~ ^[[:xdigit:]]{4}$ ]] || return 1
        left=$((16#$header))
        current=" "
        while (( left > 0 )); do
            IFS= read -r line || return 1
            left=$((left - ${#line} - 1))
            (( left >= 0 )) || return 1
            read -r serial state details <<< "$line"
            [[ $state == device && " $details " == *" usb:"* ]] || continue
            [[ $details =~ transport_id:([0-9]+) ]] || continue
            id=${BASH_REMATCH[1]}
            # A transport lasts for one connection. Ignore unrelated changes
            # so closing a mirror keeps it closed until this phone reconnects.
            current+="$id "
            if [[ $previous != *" $id "* ]]; then
                start_mirror "$serial" </dev/null || return 1
            fi
        done
        previous=$current
    done
}

if [[ ${1:-} == --watch ]]; then
    # launchd restarts the watcher if the ADB server shuts down.
    watch_usb < <(adb track-devices -l)
    exit $?
fi

devices=$(adb devices) || exit 1
found=0
while read -r serial state rest; do
    [[ "$state" == device ]] || continue
    found=1
    start_mirror "$serial" || exit 1
done <<< "$devices"

if (( ! found )); then
    echo "No devices ready. Connect your phone and approve USB debugging." >&2
    exit 1
fi
