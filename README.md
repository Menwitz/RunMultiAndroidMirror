# Android Mirror

Android Mirror runs scrcpy from the Mac menu bar. Plug in an Android phone, approve USB debugging and a mirror opens. Each authorized USB device gets its own window. You can quit Terminal.

## Install on macOS

Use a Mac with Xcode or the Apple command line tools, Swift, Android SDK Platform Tools and scrcpy. The app prefers ADB from Android Studio in `~/Library/Android/sdk/platform-tools`. Install scrcpy with `brew install scrcpy` if needed.

From the repository directory, run `./LoginMirrorMac.sh install`. This builds the app locally, installs it in `~/Applications/Android Mirror.app`, replaces the earlier Bash login agent and starts the app. Run the same command after updating the source. Installation enables launch at login.

Choose **Settings** in the phone menu to change login behavior. **Quit Android Mirror** stops the app until you open it again or log in with automatic launch enabled. Run `./LoginMirrorMac.sh uninstall` to remove the login agent and move the app to Trash. Settings, logs and captures remain on disk.

## Using the phone menu

1. Enable USB debugging on each phone. Unlock the phone and accept its prompt for this Mac. Allow notifications if you want alerts when a device needs approval.
2. Select a phone to bring its window forward, restart the mirror, rename it or change its audio and performance profile. Disconnect mirror closes that window and leaves ADB available for development. Closing a window keeps it closed until a new connection or manual launch.
3. Choose **Take screenshot** or **Record screen** to capture the selected phone. Stop recording from the same menu. Recordings are silent MP4 files. Screenshots are PNG files. **Open captures** shows `~/Movies/Android Mirror/`. Some phones cannot run a second encoder while mirroring. Protected screens may appear blank.
4. **Pause all mirrors** closes all views and stops recordings. Resume reopens the previously active devices. A recording always requires an explicit start.
5. **Arrange windows** fits mirrors on the current display. Automatic arrangement runs when the active group changes. Changes to placement or audio may briefly restart a mirror. Disable automatic arrangement to keep individual window positions. Saved bounds are sampled every five seconds while visible.

Secondary phones start muted unless you override their audio setting. The first active phone supplies audio by default. New mirrors keep the phone awake with its physical screen off and stay above other windows. Change these defaults under **Settings**.

## Performance

The balanced profile is the default. scrcpy limits the longer edge and preserves the device aspect ratio. Frame rates and bitrates are targets.

| Profile | Long edge | Frames per second | Video bitrate |
| --- | --- | --- | --- |
| Battery saver | 1280 pixels | 30 | 2 Mbps |
| Balanced | 1920 pixels | 60 | 8 Mbps |
| High quality | Native | 60 | 16 Mbps |
| Multiple devices | 1280 pixels | 30 | 4 Mbps |

## Recovery and diagnostics

The app listens for ADB changes and checks the device list every five seconds. Three consecutive server failures trigger a shared ADB restart. This can interrupt other Android debugging sessions. Restarts are limited to one every two minutes. An empty device list is valid.

Each phone retries independently after 1, 2, 4, 8 and 16 seconds. Failed starts switch to H.264 at the battery saver settings with audio off. Choose **Restart mirror** to retry the preferred profile. The app removes disconnected phones from the menu after 60 seconds by default. Reconnecting later still opens a new mirror.

After a frame counter starts, 25 seconds without a report triggers recovery. A zero frame report is healthy. This catches stalled clients, though a frozen image with a working counter can still require a manual restart. A wake event refreshes device state and resets the watchdog.

Settings live in `~/Library/Application Support/RunMultiAndroidMirror/settings.json`. Quit before editing the file manually. Device preferences use USB serials as keys. Keep this file and local logs outside the repository. The login agent sends diagnostics to `~/Library/Logs/RunMultiAndroidMirror/menu.log`.

## Scripts and tests

* `./RunScrcpyForAllDevicesMac.sh` opens all ready ADB devices, including emulators and wireless connections. Automatic discovery uses USB only.
* `./RunScrcpyForAllDevicesMac.sh --stop` closes current mirrors. A new USB connection can still start a mirror.
* `./RunDeviceOnTheGoMac.sh` opens the menu app. `./RunOnMacTmuxYabai.sh` adds optional tmux logcat panes for currently connected devices.
* `./tests/reconnect.sh` runs local checks without a phone. Add `--live` to check installed tool capabilities. GitHub Actions also checks the index and builds the native app.
* Run `git config --local core.hooksPath .githooks` to enable the repository commit check if you have no existing hooks. It requires Python 3 and rejects device log filenames, ADB output and common serial formats. It is a heuristic and can miss unusual identifiers. Run `python3 scripts/check_devices.py --all` to inspect all tracked files.

## Windows

With adb and scrcpy on PATH, run `RunScrcpyForAllDevices.bat` in Command Prompt. The native menu and recovery settings apply to macOS only.
