# BTSwitch

Mac 1.11.3 uses the Windows 1.11.2 receiver. With audio priority on, an active default Bluetooth microphone sets a 25 ms movement and drag interval. Unlimited mode opts out. On disconnect, release the mouse buttons and wait for ⇄ before pressing ⌃⌥ again. This cannot prevent all radio dropouts.

The 1.11.2 test build needs both peers updated for two-way image pacing. With audio priority enabled, a Bluetooth default Mac output or manual 63 Hz limits image uploads and downloads to about 20 KiB/s. Changes to the default output apply during transfer. Older Windows receivers still send at their original speed. At 63 Hz, extreme flicks may travel less to fit one report. Audio dropouts remain possible. Download links below refer to the stable 1.11.0 release.

[中文](README.md) · [Previous releases](https://github.com/Rzmile/BTSwitch/releases) · [Report an issue](https://github.com/Rzmile/BTSwitch/issues)

Use a Mac keyboard, mouse or trackpad with a nearby Windows PC. Press and release **Control + Option** to switch to Windows. Repeat to return to the Mac. Each computer can stay on its own Wi-Fi network.

BTSwitch is an independent, unofficial menu bar companion to [BT Remote](https://github.com/jqssun/darwin-bt-remote). It uses macOS Accessibility to operate the Direct Input switch. BT Remote handles Bluetooth HID and is installed separately. For keyboard and pointer control alone, no Windows companion app is required. Version 1.11.0 adds image support to the optional Bluetooth clipboard.

[Download macOS universal](https://github.com/Rzmile/BTSwitch/releases/download/v1.11.0/BTSwitch-1.11.0-macOS.zip) · [Download Windows x64](https://github.com/Rzmile/BTSwitch/releases/download/v1.11.0/BTSwitch-1.11.0-Windows-x64.zip) · [SHA-256 checksums](https://github.com/Rzmile/BTSwitch/releases/download/v1.11.0/BTSwitch-1.11.0-SHA256.txt)

This release fixes skipped screenshots during Bluetooth reconnection and reduces memory allocations when encoding large images.

Update both devices, including beta installations, to Mac build 26 and the portable Windows 1.11.0 receiver. Existing pairings still work. The Windows executable is unsigned.

## First run

The two utilities are locally signed, without Apple notarization. Review the source and permissions before use. The build targets macOS 13 or newer on Apple silicon and Intel. Check the App Store for the separate BT Remote requirements.

1. Install [BT Remote](https://apps.apple.com/app/id6778921831) in `/Applications/BTRemote.app`. The UI automation was developed against version 0.0.4 with English control labels. Other layouts or languages may require changes.
2. Extract `BTSwitch-1.11.0-macOS.zip`. Return to the Mac and quit the older version first. Move **BTSwitch.app** and **键鼠开关.app** to Applications, keeping their names. Alternatively, build from source below.
3. Open BT Remote, grant the required Bluetooth and Accessibility permissions, select **Setup → Low Energy**, and start advertising if needed. Pair from Windows Bluetooth settings. Verify any pairing codes on both screens.
4. In BT Remote, identify the paired PC and give it the exact alias **Windows**. Select only that device and leave Setup open with Direct Input off. A label alone cannot authenticate a device. Never guess which unknown device is yours.
5. Launch BTSwitch. macOS may ask for Accessibility access to operate BT Remote and broader control to process mouse events. These permissions are sensitive. Review the prompts carefully. Pairing and approvals are local to each Mac.
6. At **⇄**, press and release **⌃⌥**. Wait for **Win** and try moving the pointer or typing a harmless string in Notepad. Press **⌃⌥** again to return. If you see **Win ?**, verify the selected device and Direct Input state before typing anything sensitive.

## Optional Bluetooth clipboard

Keep OS Bluetooth Classic pairing in addition to BT Remote. Quit the old Windows receiver and start the portable **BTSwitch-Windows.exe** before opening BTSwitch on the Mac. Existing pairs reconnect automatically. First-time users confirm the discovered computer on both screens. Discovery is limited to OS-paired computers. The receiver only provisions a fresh credential over an authenticated, encrypted Bluetooth link after consent. If discovery fails or one side lost its saved settings, type P and press Enter for the manual fallback. M shows memory usage. The Mac helper stays connected across switches and stops when paused. No clipboard polling is needed.

- Copy with Command+C, switch with Control+Option, wait for Win✓ and paste with Ctrl+V.
- On Windows, wait for Win… to clear before copying with Ctrl+C. Switch back, wait for ⇄✓ and paste with Command+V.
- Use 测试文字连接（不传内容） to check the link without transferring clipboard text. 最近同步 shows the latest successful timings for both directions in milliseconds.

The app syncs fresh plain text, links or code up to 64 KiB in UTF-8. It also syncs a single copied image or screenshot. Files and recognized privacy markers are skipped. Pictures may be converted to JPEG at up to 1920 pixels on the long edge. The payload limit is 2 MiB. Wait for ✓ before pasting. 图片测速（不改剪贴板） times a synthetic image echo without changing either clipboard. Pause with 暂停剪贴板同步 before copying unmarked secrets. Resume and copy again. No history or cloud account is required. Clipboard content travels over Bluetooth using mutually authenticated TLS 1.3. Pairing credentials use macOS Keychain and Windows DPAPI.

On one pair of computers, the Mac received the exact text copied on Windows and the Windows receiver acknowledged a successful clipboard write in the other direction. See [device and simulation tests](docs/text-clipboard.md).

## Daily use

- Use **⌃⌥** for normal switching. **键鼠开关** starts both apps or quits both if they are running. Return to the Mac before quitting. A full shutdown disconnects Bluetooth and can require pairing again.
- Source builds enable **蓝牙音频优先** by default. While a Bluetooth device is the default Mac output, Windows pointer movement is grouped over 16 ms (about 63 Hz). Other output routes restore the saved setting. Unlimited mode opts out. Only the transport types and microphone running state are checked. No audio is captured. For headphones connected to Windows or app-specific audio routing, try 63 Hz manually.
- On the Mac, choose **⇄ → Windows 鼠标频率**. Options are 63, 125, 167 (default), 200, 250 Hz and unlimited. Changes take effect next time you switch to Windows. The default groups relative motion over approximately 6 ms. It leaves local mouse settings and the Bluetooth connection interval unchanged. Actual delivery rates vary. Try 125 Hz if the pointer trails behind.
- **松键后补发键盘状态** is enabled by default. During Windows control, the existing 150 ms check detects releases from aggregate counts and modifier state. It requests up to two fresh keyboard reports from BT Remote without reading key codes or forcing held keys up. This can help when the last report is dropped. It requires permission to post events and cannot fix a lost connection or a release missed by BT Remote itself. Change it in the ⇄ menu before switching.
- The helpers make no network requests and do not log typed text or pointer movements. They store preferences and a diagnostic status locally. Receiving devices and BT Remote are separate trust boundaries.

## Build from the repository

With Go 1.24 or newer, Xcode Command Line Tools and a logged-in macOS desktop session, run `bash build.sh` in the repository root. This runs tests and builds both apps under `build/`. For first-time installation, `bash 安装.command` builds and installs both without replacing an existing copy. Run `bash scripts/package.sh` to produce macOS and Windows x64 ZIP archives and their SHA-256 checksums in `dist/`.

See the [contribution guide](CONTRIBUTING.md) to suggest improvements or submit a pull request. Include OS and app versions, steps to reproduce and the menu bar state. Remove identifying details, pairing codes and input content. When changing input handling, describe what you tested on real devices.

## License

BTSwitch and the launcher are available under the [MIT License](LICENSE). Keep the copyright and permission notices when redistributing them. [BT Remote](https://github.com/jqssun/darwin-bt-remote) is separately distributed under its own license.
