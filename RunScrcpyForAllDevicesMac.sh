#!/bin/bash
set -eu
app="$HOME/Applications/Android Mirror.app"
bin="$app/Contents/MacOS/AndroidMirror"
if [[ ! -x "$bin" ]]; then
    echo "Run ./LoginMirrorMac.sh install first." >&2
    exit 1
fi
case ${1:-} in
    --stop) "$bin" stop || [[ $? == 2 ]] ;;
    --watch) open -g "$app" ;;
    "")
        # A manual launch also includes ready network devices and emulators.
        if ! "$bin" start; then
            open -g "$app"
            for i in {1..20}; do sleep 0.5; "$bin" start && exit 0; done
            exit 1
        fi ;;
    *) echo "Usage: $0 [--stop | --watch]" >&2; exit 1 ;;
esac
