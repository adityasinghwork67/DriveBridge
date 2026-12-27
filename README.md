# DriveBridge

<p align="center">
  <img src="Resources/AppIcon.png" alt="DriveBridge icon" width="160" />
</p>

A lightweight, native macOS SwiftUI app to safely manage **NTFS**, **FAT32**, and **exFAT** external drives (USB pen drives, SD cards, and external SSDs).

## Features

- **FAT32 & exFAT:** Native macOS full **read/write** support, storage breakdown, safe verify, and safe eject.
- **NTFS:** Native **read-only** support plus **read/write** mounting via `macFUSE` + `ntfs-3g-mac`.
- **Mislabeled NTFS detection:** Surfaces external drives whose GPT partition label appears as `Apple_APFS` / `File System: None` so you can attempt safe read-only or read/write NTFS mounting without erasing data.
- **Non-destructive by design:** Never formats or erases drives, and never passes `remove_hiberfile` automatically (warns if Windows Fast Startup left the volume locked).
- **Menu bar extra:** Quick Finder access and safe eject straight from the macOS menu bar.
- **Activity log:** Every action and error is shown transparently inside the app.

## Requirements

- macOS 13.0+ (Apple Silicon `arm64`)
- Xcode Command Line Tools (`swiftc`)
- **Optional (only needed for NTFS writing):**
  ```bash
  brew install --cask macfuse
  brew trust --formula gromgit/fuse/ntfs-3g-mac
  brew install gromgit/fuse/ntfs-3g-mac
  ```
  > FAT32 and exFAT already work with full read/write natively — no extra drivers required.

## Build & Install

```bash
chmod +x build_app.sh
./build_app.sh
cp -R dist/DriveBridge.app /Applications/
open /Applications/DriveBridge.app
```

## License

MIT
