# Unmoor

**Clean. Eject. Disconnect.**

Unmoor is a native macOS menu bar utility that removes macOS metadata from external storage before ejecting it. It is built for retro gaming handhelds using ES-DE and similar frontends, and also works with supported drives used by Windows computers, cameras, TVs and car audio systems.

## Install

1. Download the DMG from [Releases](https://github.com/matthewjrallen/unmoor/releases).
2. Open the DMG and drag Unmoor into Applications.
3. Open Unmoor from Applications. Use the eject icon in the menu bar.

Unmoor requires macOS 14 or later. The universal app supports Apple Silicon and Intel. The current pre-release is ad hoc code-signed and has no Apple notarization ticket. If macOS blocks the first launch, first attempt to open Unmoor, then go to **System Settings → Privacy & Security** and choose **Open Anyway** for Unmoor if your Mac allows it. Use downloads from this repository. [Apple’s instructions for opening an app from an unidentified developer](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unidentified-developer-mh40616/mac)

If you installed 1.0.0, download and install 1.0.1 manually once. The 1.0.0 updater URL redirects through HTTP, which macOS blocks. Subsequent checks use the direct HTTPS feed.

## Clean a drive

Connect a mounted USB drive, memory card or external disk. Choose **Scan for Unwanted Files** to preview relative paths, or choose **Clean & Eject** on the volume. When macOS confirms the operation, Unmoor displays **Safe to disconnect**. **Clean & Eject All** lists its included volumes and works through physical devices one at a time.

For a ROM such as `roms/snes/Super Mario World.sfc`, Retro Gaming removes the corresponding `._Super Mario World.sfc` when it has an AppleDouble header, and removes Finder’s `.DS_Store`. The original ROM, archives, saves, ES-DE settings, artwork and Android `.nomedia` files are preserved. AppleDouble detection works independently of the ROM extension.

| Profile | What it cleans |
| --- | --- |
| Retro Gaming | Finder folder views, validated AppleDouble sidecars, and root Spotlight, event and temporary metadata. AppleDouble can contain Mac-specific resource forks and extended attributes. |
| Standard | Finder folder views. |
| Custom | The metadata categories you enable in Settings. Volume Trash and custom icons start disabled. Emptying Trash requires confirmation every time. |

## Storage and safety

Unmoor supports locally mounted FAT, exFAT, APFS, Mac OS Extended and NTFS volumes. A read-only volume can be scanned and ejected. Physical partitions are grouped for ejection, and separately mounted siblings are shown before they are unmounted. Unmoor uses normal macOS unmount and eject requests. If macOS reports a device in use, close apps and Finder windows using it, then choose **Retry Eject**.

Internal and startup disks, network shares, disk images, Time Machine volumes and recovery volumes are excluded from cleaning. Android MTP connections do not appear as mounted drives. External APFS containers spanning several physical stores are skipped when Unmoor cannot verify their mount boundaries. Drive preferences persist by volume UUID when available. Without an unambiguous identifier, they apply to the current connection.

The scanner skips symbolic links and other mounted file systems. Permissions can prevent inspection or deletion, and macOS can recreate metadata after verification. A partial clean is reported separately from the ejection result. The scan size represents logical file sizes. File and drive information stays on the Mac.

## Development and updates

Build with `scripts/build.sh` and run the automated temporary-filesystem and mocked-device checks with `scripts/test.sh`. The app uses SwiftUI, Disk Arbitration, ServiceManagement, and [Sparkle 2](https://sparkle-project.org). See [releasing](RELEASING.md), the [manual hardware checklist](Tests/Manual-Regression.md), [changelog](CHANGELOG.md), [roadmap](ROADMAP.md), and [third-party acknowledgements](THIRD_PARTY_NOTICES.md).
