# Niimbot BT Driver

<img align="right" src="docs/niimbot-b1-pro.jpg" alt="Niimbot B1 Pro with its blue Bluetooth indicator lit" width="220" hspace="28">

Print to a Niimbot B1 Pro over Bluetooth from the macOS print dialog. You can preview a label before printing, paste a PDF or image into the app, or submit a batch from a terminal or Codex.

### Install from a release

1. Download the macOS ZIP from [GitHub Releases](https://github.com/smartlime/niimbot-bt-driver/releases).
2. Extract the ZIP and move **Niimbot BT Driver.app** to **Applications**. Open it from there so the installed Codex skill can keep using the same app path.
3. The app requires macOS 14 or later and supports Apple silicon and Intel Macs. This release is not notarized. If macOS blocks the first launch, follow [Apple’s instructions for opening a trusted app](https://support.apple.com/en-us/102445).
4. Turn on the printer, allow Bluetooth access if prompted, and click **Add System Printer**. In the macOS print dialog, select **Niimbot B1 Pro Bluetooth** and 50 × 30 mm paper.

<br clear="all">

## Build from source

1. Use macOS 14 or later and install the Xcode Command Line Tools if needed.
2. Run `./build.sh` from the repository. Open `build/Niimbot BT Driver.app`.
3. Load a 50 × 30 mm label roll, turn on the B1 Pro, and keep it near the Mac. Allow Bluetooth access if macOS asks. The app connects directly over Bluetooth Low Energy.
4. Click **Add System Printer** once. In any macOS print dialog, choose **Niimbot B1 Pro Bluetooth** and select 50 × 30 mm media. If more than one B1 Pro is available, choose the device in the app.

## Preview and print

![Niimbot BT Driver in Emulation, with the label centered above Send to Printer](docs/niimbot-emulation-wide.png)

**Emulation** is the startup mode. It displays the black-and-white raster that will go to the printer. **Send to Printer** prints that label. Set the mode to **Bluetooth** to print incoming jobs immediately.

- **Open…** and **Edit → Paste** preview PDFs and images in Emulation. Paste also accepts files copied in Finder.
- **Test** uses the included test label in the selected mode.
- **Printer Info** shows the available device, status, and label roll data. A successful read stays available until the app quits.
- The current layout is 50 × 30 mm at 300 dpi, with about 48 mm of printable width. Black artwork remains black. The app represents gray tones with dot coverage.

The local print service listens on `localhost:18632` while the app runs. The macOS queue stays registered when the app quits and can be used again after reopening the app.

## Print from a terminal

Build the app first. Run these commands from the checkout:

```sh
tool=.agents/skills/niimbot-print/scripts/niimbot-print

"$tool" --status
"$tool" --setup
"$tool" --preview label.pdf
"$tool" --print --copies 2 label.pdf label.png
```

With a file and no mode flag, the helper opens a preview. Pass `--print` to print immediately. The helper starts the app when needed and accepts multiple PDFs and images in order. It uses the selected B1 Pro or the only compatible printer it finds. Pass `--printer "exact Bluetooth name"` when choosing among multiple devices.

`--setup` finds and checks the printer, then registers the macOS queue if needed. If discovery fails, check that the printer is on and nearby and that Niimbot BT Driver has permission in **System Settings → Privacy & Security → Bluetooth**. If a phone or another app is already connected to the printer, disconnect it there and retry setup.

## Print from Codex

From this checkout, use `$niimbot-print` to invoke the [project skill](.agents/skills/niimbot-print/SKILL.md). For other projects, choose **Niimbot BT Driver → Install Skill** once, then invoke `$niimbot-print` in Codex. The skill loads only when explicitly invoked. It defaults to preview and uses direct printing when requested.

## Credits and license

© 2026 by Evgeny Varnakov. [Website](https://varnakov.ru/) · [Repository](https://github.com/smartlime/niimbot-bt-driver)

The source code uses the [GNU General Public License v3](LICENSE). Protocol references include the [B1 Pro implementation notes](https://github.com/iscarelli/niimbot-web-bluetooth/blob/main/docs/protocol-v4.md) and [printer response reference](https://printers.niim.blue/interfacing/proto/).

Test label photograph: K. E. Tsiolkovsky. Kaluga, c. 1924. Unknown photographer / Public Domain.
