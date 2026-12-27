#!/bin/bash
set -eu
# Keep optional logcat panes, with all mirrors managed by the same app.
"$(dirname "$0")/RunScrcpyForAllDevicesMac.sh"
command -v tmux >/dev/null || { echo "Install tmux for logcat panes." >&2; exit 1; }
session=android_logs
if ! tmux has-session -t "=$session" 2>/dev/null; then
    while read -r id state rest; do
        [[ "$state" == device ]] || continue
        if tmux has-session -t "=$session" 2>/dev/null; then
            tmux split-window -t "$session" -d adb -s "$id" logcat -v color
            tmux select-layout -t "$session" tiled
        else
            tmux new-session -d -s "$session" adb -s "$id" logcat -v color
        fi
    done < <(adb devices)
fi
if command -v yabai >/dev/null; then yabai -m space --layout bsp; fi
exec tmux attach-session -t "=$session"
