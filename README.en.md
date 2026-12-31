# BTSwitch

[中文](README.md) · [Download for macOS](https://github.com/Rzmile/BTSwitch/releases/latest) · [Report an issue](https://github.com/Rzmile/BTSwitch/issues)

Use a Mac keyboard, mouse or trackpad with a nearby Windows PC. Press and release **Control + Option** to switch to Windows. Repeat to return to the Mac. Each computer can stay on its own Wi-Fi network.

BTSwitch is an independent, unofficial menu bar companion to [BT Remote](https://github.com/jqssun/darwin-bt-remote). It uses macOS Accessibility to operate the Direct Input switch. BT Remote handles Bluetooth HID and is installed separately. Windows needs Bluetooth and no companion app. Clipboard sync is outside the scope of this project.

## First run

The two utilities are locally signed, without Apple notarization. Review the source and permissions before use. The build targets macOS 13 or newer on Apple silicon and Intel. Check the App Store for the separate BT Remote requirements.

1. Install [BT Remote](https://apps.apple.com/app/id6778921831) in `/Applications/BTRemote.app`. The UI automation was developed against version 0.0.4 with English control labels. Other layouts or languages may require changes.
2. From [Releases](https://github.com/Rzmile/BTSwitch/releases/latest), extract `BTSwitch-1.9.1-macOS.zip`. Move **BTSwitch.app** and **键鼠开关.app** to Applications, keeping their names. Alternatively, build from source below.
3. Open BT Remote, grant the required Bluetooth and Accessibility permissions, select **Setup → Low Energy**, and start advertising if needed. Pair from Windows Bluetooth settings. Verify any pairing codes on both screens.
4. In BT Remote, identify the paired PC and give it the exact alias **Windows**. Select only that device and leave Setup open with Direct Input off. A label alone cannot authenticate a device. Never guess which unknown device is yours.
5. Launch BTSwitch. macOS may ask for Accessibility access to operate BT Remote and broader control to process mouse events. These permissions are sensitive. Review the prompts carefully. Pairing and approvals are local to each Mac.
6. At **⇄**, press and release **⌃⌥**. Wait for **Win** and try moving the pointer or typing a harmless string in Notepad. Press **⌃⌥** again to return. If you see **Win ?**, verify the selected device and Direct Input state before typing anything sensitive.

## Daily use

- Use **⌃⌥** for normal switching. **键鼠开关** starts both apps or quits both if they are running. Return to the Mac before quitting. A full shutdown disconnects Bluetooth and can require pairing again.
- On the Mac, choose **⇄ → Windows 鼠标频率**. Options are 125, 167 (default), 200, 250 Hz and unlimited. Changes take effect next time you switch to Windows. The default groups relative motion over approximately 6 ms. It leaves local mouse settings and the Bluetooth connection interval unchanged. Actual delivery rates vary. Try 125 Hz if the pointer trails behind.
- The helpers make no network requests and do not log typed text or pointer movements. They store preferences and a diagnostic status locally. Receiving devices and BT Remote are separate trust boundaries.

## Build from the repository

With Xcode Command Line Tools and a logged-in macOS desktop session, run `bash build.sh` in the repository root. This runs tests and builds both apps under `build/`. For first-time installation, `bash 安装.command` builds and installs both without replacing an existing copy. Run `bash scripts/package.sh` to produce a ZIP and SHA-256 checksum in `dist/`.

See the [contribution guide](CONTRIBUTING.md) to suggest improvements or submit a pull request. Include OS and app versions, steps to reproduce and the menu bar state. Remove identifying details, pairing codes and input content. When changing input handling, describe what you tested on real devices.

## License

BTSwitch and the launcher are available under the [MIT License](LICENSE). Keep the copyright and permission notices when redistributing them. [BT Remote](https://github.com/jqssun/darwin-bt-remote) is separately distributed under its own license.
