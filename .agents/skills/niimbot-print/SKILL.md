---
name: niimbot-print
description: Preview, print, and set up labels on a Niimbot B1 Pro through the Niimbot BT Driver macOS app. Explicitly invoke this skill for this printer.
---

# Print with Niimbot BT Driver

Use `scripts/niimbot-print` relative to this skill. From a source checkout, run `./build.sh` once first. The installed skill uses the helper inside the app bundle.

## Choose a print mode

- For requests to prepare, show, or generally print a label, prefer `scripts/niimbot-print --preview "/absolute/path/label.pdf"` unless the user explicitly requests immediate physical printing. The helper opens the app in Emulation and loads the final print raster. Tell the user that **Send to Printer** is ready. Do not click it yourself.
- For an explicit request to print immediately, run `scripts/niimbot-print --print "/absolute/path/label.pdf"`. Report success only when the command succeeds. If the result is unknown or the request timed out after acceptance, check with the user before retrying because some labels may have printed.
- Both modes accept multiple PDF or image files in order, and `--copies N` applies to the whole job. The app uses 50 × 30 mm labels at 300 dpi, with about 48 mm of printable width. Preserve the requested file order and count.

## First use and printer selection

1. Run `scripts/niimbot-print --status` to check the app's selected printer and macOS queue. Prefer its configured compatible printer. With one available B1 Pro the app selects it automatically. If several remain and the user has not picked one, ask which to use or pass the user's choice as `--printer "exact Bluetooth name"`. Leave the Mac's default printer setting alone.
2. If the queue is missing, run `scripts/niimbot-print --setup`. It discovers compatible devices, connects to verify the printer, and registers **Niimbot B1 Pro Bluetooth** in macOS. Setup never prints a label.
3. For an unopened or undiscovered printer, have the user load a label roll, turn the printer on, and keep it near the Mac. The app connects directly over Bluetooth Low Energy. Accept the macOS Bluetooth prompt for Niimbot BT Driver or enable it in **System Settings → Privacy & Security → Bluetooth**. If another device is holding the connection, disconnect it there and retry setup. If discovery still fails, report the error. A local file can still be previewed while printer setup is pending.
