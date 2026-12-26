# ScreenFit

[简体中文](README.md) · [Website](website/index.html) · [Display library](website/library/index.html) · [Contributing](CONTRIBUTING.md) · [MIT license](LICENSE)

**Your Mac desktop. Sized to fit.**

[Download ScreenFit 1.5.0 for Mac](https://github.com/weiyouz/ScreenFit/releases/download/v1.5.0/ScreenFit-1.5.0-AppleSilicon.zip) · [SHA-256](https://github.com/weiyouz/ScreenFit/releases/download/v1.5.0/ScreenFit-1.5.0-AppleSilicon.zip.sha256) · [GitHub releases](https://github.com/weiyouz/ScreenFit/releases)

For Apple silicon and macOS 14 or later. This preview uses an ad hoc signature and has not been notarized by Apple. Unzip it on the Mac and read the included Getting Started guide before installing.

ScreenFit is a free menu bar app for the Mac being controlled. It matches the device name shown by UU Remote to a local profile, creates a temporary virtual display and checks which display UU is streaming. On disconnect, it checks that the original displays are available before removing the temporary one and attempting to restore the layout.

[![ScreenFit showing a simulated connection and sample devices](website/assets/screens/en-light.avif)](website/index.html)

## Getting started

This preview targets Apple silicon Macs running macOS 14 or later. To build it, install a macOS SDK and Swift 5.9 or later, then run the following command from the repository root.

```sh
./scripts/build.sh
```

The resulting `dist/ScreenFit.app` has an ad hoc signature. It has not been notarized by Apple. Test the first connection **at the Mac**. Finish any remote session and quit other display companions before changing installations.

1. Move ScreenFit into Applications and open it. Grant the requested Accessibility or Device Control and Data Access permission. ScreenFit uses it to read UU's device list and session details.
2. In UU, open the full device list. In ScreenFit, choose **Add from UU**. You can also use **Profiles → Add manually** with the exact name shown by UU. Use a local alias if you prefer a shorter label.
3. Choose the model, panel and orientation. Check the stream and desktop sizes before saving. A 2560 × 1600 stream with 2× HiDPI gives you a 1280 × 800 desktop.
4. Connect from the phone or tablet. If needed, choose the display starting with `ScreenFit · ` in UU's display menu.

ScreenFit has English, Simplified Chinese, Traditional Chinese, Japanese, Korean, German, French and Spanish interfaces. Choose **Settings → Appearance → Language**, or follow the system. Detection still depends on the labels and session information exposed by UU Remote. Switching ScreenFit's language does not change them.

## Choose a comfortable size

- Start with the offline library of 15 models and 17 panels or a common aspect ratio. Enter your own dimensions if a toolbar or inset changes the usable area. The original manufacturer links are in [the catalog](Sources/UUDisplay/UI/catalog.json).
- Pick a larger text size or more workspace. Adjust the top and bottom insets independently of text size. A 6% setting reserves about 6% on each side of the vertical axis. Keep up to eight favorites for each device.
- A device name alone cannot identify a foldable's active panel or detect a rotation. Select these explicitly. Only a unique model match can prefill a new profile.
- When the session and recovery guard are ready, **Try for 20s** checks a change before storing it. Saving requires confirmation that UU is streaming the expected display. On timeout, cancellation or failure, ScreenFit attempts to revert.

## Restore displays

Press **Control + Option + Command + 9** on the Mac or choose **Restore displays** from the menu bar. Reconnect any unplugged monitor. With ScreenFit installed in Applications you can also run the following command.

```sh
"/Applications/ScreenFit.app/Contents/MacOS/ScreenFit" --recover
```

Use `--displays` for a read-only check. Auto-select can temporarily turn off the local displays. Single-display and multi-display switching are separately opt-in on a fresh installation. Mirroring or unrecognized displays can block switching. Switching uses private macOS APIs. Check recovery again after updates to UU or macOS.

## Back up or share

**Personal profiles** contain device names, aliases and display preferences. In Profiles, export a file to a folder of your choice, including a synced folder. Import selected devices on another Mac. Review changes first. ScreenFit retains up to ten local snapshots of existing profiles. Keep these files private.

**Community presets** contain one model panel, orientation, stream size, HiDPI option, inset, use case and schema identifier. In the device editor choose **Preview share** or **Import preset**. No file is automatically uploaded or applied. The [website](website/README.md) works offline. The [optional review service](community/README.md) runs on loopback for testing and requires manual approval of submissions and feedback. No public service is configured.

For compatibility with the earlier 1.2.0 distribution, the app keeps its bundle ID and uses `~/Library/Application Support/UUAdaptive/`. The local log at `~/Library/Logs/UUAdaptive.log` may include device names. Permissions, display identities, layout, auto-select policy and logs stay on this Mac.

## Development

Run `./scripts/test-connection.sh` and `./scripts/test-desktop.sh` to simulate connection changes and recovery. Run `./scripts/test-community.sh` with Python 3.9+ and Node.js 18+ to check the site, profile exchange, review queue and the Mac UI. The isolated WebKit suite can also run on its own with `./scripts/test-dashboard.sh`. See [translations](docs/translations.md) and [contributor notes](CONTRIBUTING.md).

Run `./scripts/package.sh` to build an Apple silicon preview archive, or `python3 scripts/package-site.py` for an offline website archive with the verified app ZIP. Use `--online` for a smaller website archive that downloads the app from GitHub Releases. Both scripts write to `dist/` and include a SHA-256 checksum file. Neither publishes a release.

## Credits

Derived from [UUyc companion v1.1.3 by AoyamaShou](https://github.com/aoyamashou/UUyc-companion/tree/v1.1.3), at commit `f5e45dc6d8c5f5fcae2011774d5c735d25ab8fa1`. The upstream [virtual display declarations](Sources/CGVirtualDisplayBridge/include/CGVirtualDisplay.h) credit [FreeDisplay](https://github.com/huberdf/FreeDisplay). ScreenFit retains the original MIT copyright and license. It is independent of NetEase.
