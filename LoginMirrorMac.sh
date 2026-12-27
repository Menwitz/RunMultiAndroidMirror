#!/bin/bash
set -eu
cd "$(dirname "$0")"
root="$HOME/Library/Application Support/RunMultiAndroidMirror"
label=local.RunMultiAndroidUSB
domain="gui/$(id -u)"
agent="$HOME/Library/LaunchAgents/$label.plist"
app="$HOME/Applications/Android Mirror.app"
bin="$app/Contents/MacOS/AndroidMirror"
logs="$HOME/Library/Logs/RunMultiAndroidMirror"

# Stop only jobs belonging to this launcher, including earlier Bash versions.
unload() {
    if [[ -x "$bin" ]]; then "$bin" quit || true; sleep 1; fi
    if launchctl print "$domain/$label" >/dev/null 2>&1; then
        launchctl bootout "$domain/$label"
    fi
    while read -r pid code name; do
        [[ "$name" == local.RunMultiAndroidMirror.* ]] || continue
        launchctl remove "$name"
    done < <(launchctl list)
}

if [[ -e "$app" ]]; then
    [[ "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" == local.RunMultiAndroidMirror.app ]] ||
        { echo "A different app already uses this name." >&2; exit 1; }
fi
case ${1:-} in
    uninstall)
        unload
        rm -f "$agent" "$root/login.plist" "$root/launcher.sh"
        if [[ -d "$app" ]]; then mv "$app" "$HOME/.Trash/Android Mirror $(date +%s).app"; fi
        echo "Removed Android Mirror. Settings and captures were kept."
        exit 0 ;;
    install) ;;
    *) echo "Usage: $0 install | uninstall" >&2; exit 1 ;;
esac

export PATH="$HOME/Library/Android/sdk/platform-tools:$PATH:/opt/homebrew/bin:/usr/local/bin"
command -v adb >/dev/null || { echo "Install Android SDK Platform Tools." >&2; exit 1; }
command -v scrcpy >/dev/null || { echo "Install scrcpy with Homebrew." >&2; exit 1; }
adb help | grep -Fq 'devices [-l]' || { echo "Update ADB." >&2; exit 1; }
scrcpy --help | grep -q -- '--no-playback' || { echo "Update scrcpy." >&2; exit 1; }
umask 077
mkdir -p "$root" "$logs" "$HOME/Applications" "$(dirname "$agent")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# Build and validate before interrupting an existing mirror.
./scripts/build.sh "$tmp/Android Mirror.app"
config="$tmp/login.plist"
plutil -create xml1 "$config"
plutil -insert Label -string "$label" "$config"
plutil -insert ProgramArguments -array "$config"
plutil -insert ProgramArguments -string "$bin" -append "$config"
plutil -insert RunAtLoad -bool true "$config"
plutil -insert EnvironmentVariables -dictionary "$config"
plutil -insert EnvironmentVariables.PATH -string "$(dirname "$(command -v adb)"):$(dirname "$(command -v scrcpy)"):/usr/bin:/bin:/usr/sbin:/sbin" "$config"
plutil -insert StandardErrorPath -string "$logs/menu.log" "$config"
plutil -insert StandardOutPath -string "$logs/menu.log" "$config"
plutil -lint "$config"
unload
if [[ -d "$app" ]]; then mv "$app" "$tmp/previous.app"; fi
mv "$tmp/Android Mirror.app" "$app"
install -m 600 "$config" "$root/login.plist"
install -m 600 "$config" "$agent"
launchctl bootstrap "$domain" "$agent"
echo "Installed Android Mirror and enabled launch at login."
