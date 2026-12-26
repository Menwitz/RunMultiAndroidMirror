#!/bin/bash
set -eu
label=local.RunMultiAndroidUSB
domain="gui/$(id -u)"
plist="$HOME/Library/LaunchAgents/$label.plist"
worker="$HOME/Library/Application Support/RunMultiAndroidMirror/launcher.sh"
logs="$HOME/Library/Logs/RunMultiAndroidMirror"

unload() {
    if launchctl print "$domain/$label" >/dev/null 2>&1; then
        launchctl bootout "$domain/$label"
    fi
}

case ${1:-} in
    uninstall)
        unload
        rm -f "$plist" "$worker"
        exit 0 ;;
    install) ;;
    *) echo "Usage: $0 install | uninstall" >&2; exit 1 ;;
esac

adb_path=$(command -v adb)
scrcpy_path=$(command -v scrcpy)
tools="${adb_path%/*}:${scrcpy_path%/*}:/usr/bin:/bin:/usr/sbin:/sbin"
umask 077
mkdir -p "$(dirname "$plist")" "$(dirname "$worker")" "$logs"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
config="$tmp/agent.plist"
# Build the plist as typed data so spaces and XML characters remain literal.
plutil -create xml1 "$config"
plutil -insert Label -string "$label" "$config"
plutil -insert ProgramArguments -array "$config"
for arg in /bin/bash "$worker" --watch; do
    plutil -insert ProgramArguments -string "$arg" -append "$config"
done
plutil -insert EnvironmentVariables -dictionary "$config"
plutil -insert EnvironmentVariables.PATH -string "$tools" "$config"
plutil -insert RunAtLoad -bool true "$config"
plutil -insert KeepAlive -bool true "$config"
plutil -insert ThrottleInterval -integer 10 "$config"
plutil -insert StandardOutPath -string "$logs/usb.log" "$config"
plutil -insert StandardErrorPath -string "$logs/usb.log" "$config"
plutil -lint "$config"
source_script="$(dirname "$0")/RunScrcpyForAllDevicesMac.sh"
/bin/bash -n "$source_script"
unload
install -m 600 "$source_script" "$worker"
install -m 600 "$config" "$plist"
launchctl bootstrap "$domain" "$plist"
echo "USB mirroring enabled for all authorized USB devices."
