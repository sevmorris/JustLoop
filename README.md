<p align="center">
  <img src="assets/icon.png" width="128" alt="JustLoop icon">
</p>

# JustLoop

**Audio Looper for macOS**

> **Retired on 2026-09-24.** JustLoop gets no further updates, and this repository is archived and kept for reference. Its last release, v1.4, stays downloadable, and it has no successor.

Drop an audio file and it loops. That's it.

## Design Philosophy

JustLoop is intentionally minimal. It does one thing — loops audio — and gets out of the way. No timeline, no editing, no complexity. Drop, play, adjust gain if needed.

## Download

**[JustLoop v1.4 (DMG)](https://github.com/sevmorris/JustLoop/releases/latest/download/JustLoop-v1.4.dmg)**

> ⚠️ **Important — Read Before First Launch**
>
> macOS will block the app with a malware warning because it is not notarized with Apple. After mounting the DMG and dragging JustLoop to Applications, **you must run this command in Terminal:**
>
> ```
> xattr -cr /Applications/JustLoop.app
> ```
>
> Without this step, macOS will refuse to open the app.

## Features

- **Drag & Drop**: Drop audio files onto the window to load and loop
- **Gain Control**: 0–200% with double-click to reset
- **Menu Bar Player**: Quick access via the menu bar
- **Keyboard Shortcuts**: Space to play/stop, ⌘O to open
- **Open With**: Works with macOS "Open With" context menu
- **Format Support**: Any format supported by macOS (WAV, AIFF, MP3, AAC, FLAC, etc.)

## System Requirements

- macOS 13.0 (Ventura) or later

## Building

```bash
xcodebuild -project JustLoop.xcodeproj -scheme JustLoop -configuration Release
```

## License

Copyright © 2026 Seven Morris

This program is free software: you can redistribute it and/or modify it under the terms of the [GNU General Public License v3.0](LICENSE).
