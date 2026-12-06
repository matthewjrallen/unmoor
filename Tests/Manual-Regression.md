# Disposable microSD regression checklist

Use a disposable FAT32 or exFAT microSD card and a reader. All data on the card should be replaceable. Add test files named `Game With Spaces.sfc`, `冒険.chd`, and `Archive.zip` and record their SHA-256 checksums. Include sample saves, BIOS, emulator settings, ES-DE gamelists and artwork, and Android `.nomedia` files. Copy a file with macOS extended attributes through Finder to produce a real AppleDouble sidecar. Include a plain-text file beginning with `._` and a nested `.DS_Store`.

- [ ] Open the installer DMG, drag Unmoor into Applications and open it. Confirm there is a menu bar item and that no app window or Dock icon appears at launch.
- [ ] Open Settings, close and reopen it, change a benign preference, then relaunch and verify the setting persists. Check light and dark appearances and keyboard navigation.
- [ ] Insert the card and verify the displayed volume name, free and total capacity, usage, format and connection. Unmount and remount in Finder to verify the list updates.
- [ ] Scan in Retro Gaming. Accept the one-time explanation. Expand categories, verify relative paths and logical size, and confirm the card’s files remain in place. Start a scan on a large library and cancel it.
- [ ] Clean Only. Remount and verify hashes and original file modification times. Confirm AppleDouble sidecars and nested Finder metadata were removed, and the plain-text `._` file, saves, archives and Android files remain.
- [ ] Select Standard and repeat with a new sidecar. Change per-volume settings, reconnect, and confirm the profile and exclusions persist. With Custom, verify Trash and custom icons require enabling. Use only disposable files when confirming Trash removal.
- [ ] Start Clean & Eject while a Terminal process has its working directory on the card. Verify the busy message and Retry Eject. Release the working directory and retry.
- [ ] Run Clean & Eject from scan results. Verify Finder unmounts the card before Unmoor says it is safe to disconnect.
- [ ] With two disposable drives, verify batch review and per-drive profiles. Include a two-partition device and confirm that unselected mounted siblings are named before unmounting and that cancelling leaves both mounted.
- [ ] Check a write-protected card or read-only NTFS volume. Verify scan and Eject Only remain available and cleaning is disabled.
- [ ] Disconnect a disposable drive during a scan and verify the app recovers. Test a restricted folder and verify the result lists the inspection or deletion failure.
- [ ] Verify disk images, network shares and a Time Machine disk stay out of the cleaning list. Test an external APFS drive and multi-volume container on a machine with no data at risk.
- [ ] Verify completion notification and sound using the corresponding opt-in controls.
- [ ] On an isolated account or a disposable installed copy, try Sparkle’s native update check. With a newer signed test release, verify Stable excludes beta, Pre-release can receive both channels, and update installation waits for active storage work.

## Automated coverage

`scripts/test.sh` uses disposable temporary directories and mocked ejection and boundary conditions. It does not exercise a physical USB or SD controller.
