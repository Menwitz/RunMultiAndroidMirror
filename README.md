# MultiScrcpyRunner: Automate `scrcpy` for Multiple Devices

## Introduction
`MultiScrcpyRunner` is a batch script designed to simplify the management of multiple Android devices connected to a computer. It automatically detects connected devices, launches `scrcpy` instances for each one, and offers customizable options such as turning the device's screen off, keeping the `scrcpy` window always on top, and disabling the screensaver on the computer for uninterrupted monitoring.

## Prerequisites
- Windows or macOS
- ADB (Android Debug Bridge) installed and configured
- `scrcpy` installed and accessible from the command line
- USB debugging enabled on all Android devices to be connected
- On macOS, use the ADB copy from Android Studio if installed. Install scrcpy with `brew install scrcpy`.

## Installation
1. Clone this repository to your local machine using `git clone https://github.com/Menwitz/RunMultiAndroidMirror.git`
2. Navigate to the cloned directory.
3. Ensure that `adb` and `scrcpy` are in your system's PATH.

## Usage
Windows
1. Open Command Prompt.
2. Navigate to the directory containing RunScrcpyForAllDevices.bat.
3. Execute the script:
   `RunScrcpyForAllDevices.bat`

### macOS

Run `./RunScrcpyForAllDevicesMac.sh` from the repository directory. Each ready device gets a background job for this login session. You can quit Terminal. Running the launcher again skips devices it already manages. The mirror stays on top and the phone screen turns off.

If USB drops, the script waits for the same phone and opens the mirror again when ADB is ready. Approve debugging on the phone if prompted. If scrcpy fails to start, the script retries three times at two second intervals.

Close a mirror to stop that phone. Run `./RunScrcpyForAllDevicesMac.sh --stop` to stop all mirrors started by this launcher, including jobs waiting for disconnected phones. With automatic launch enabled, the next USB connection starts a new session.

#### Open a mirror on USB connection

Run `./LoginMirrorMac.sh install` once. No phone needs to be connected during setup. At login and whenever a device connects, the agent opens a separate scrcpy window for each authorized Android device on USB. Wireless connections and emulators are ignored by the agent. The manual launcher still includes all ready ADB devices.

Enable USB debugging on each phone and approve this Mac when prompted. The agent also accepts other authorized Android devices, including tablets. It uses the same screen settings for every device.

Closing the mirror keeps it closed until you reconnect the phone or run the launcher yourself. To disable automatic launch, run `./LoginMirrorMac.sh uninstall`. Close any open mirror separately.

The installer copies the launcher into `~/Library/Application Support/RunMultiAndroidMirror/` so macOS can run it without accessing Documents. Run the installer again after changing the script.

Logs are in `~/Library/Logs/RunMultiAndroidMirror/`.

Run `bash tests/reconnect.sh` to test the reconnect behavior without a phone.

### Customization
You can customize the script parameters to suit your needs. Open `RunScrcpyForAllDevices.bat` in a text editor and modify the `scrcpy` command line options as desired.

## Contributing
Contributions are what make the open-source community such an amazing place to learn, inspire, and create. Any contributions you make are **greatly appreciated**.

Please follow these steps to contribute:
1. Fork the Project
2. Create your Feature Branch (`git checkout -b feature/AmazingFeature`)
3. Commit your Changes (`git commit -m 'Add some AmazingFeature'`)
4. Push to the Branch (`git push origin feature/AmazingFeature`)
5. Open a Pull Request

## License
Distributed under the MIT License. See `LICENSE` for more information.

## Acknowledgments
- Thanks to the `scrcpy` team for providing such a versatile tool.
- This project was inspired by the need for managing multiple devices efficiently in a development environment.
