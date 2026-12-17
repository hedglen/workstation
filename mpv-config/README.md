# mpv for Workstation

Windows 11 / NVIDIA / ASUS 4K OLED, `gpu-next` with ArtCNN + CfL shaders, ModernZ, thumbfast.

**This folder is the live mpv config.** `%APPDATA%\mpv` is a junction to it, so
mpv reads and writes here directly. Edit files here, restart mpv, commit.

## Setup on a PC

Close mpv, then:

```powershell
cd "$HOME\workstation\mpv-config"
.\install.ps1            # preview: shows whether AppData\mpv is linked
.\install.ps1 -Apply     # rename an existing AppData\mpv to mpv.backup-<time>, then link
.\install.ps1 -Verify    # run mpv once and show which mpv.conf it read
```

To undo: close mpv, remove the `%APPDATA%\mpv` junction (`(Get-Item $env:APPDATA\mpv).Delete()`
removes only the link) and rename the backup folder back to `mpv`.

A `portable_config` folder beside `mpv.exe` overrides AppData. Keep none.

## What lives here

- `mpv.conf`, `input.conf`, `script-opts/`: settings and key bindings. `mpv-keys-cheat-sheet.html` lists the keys.
- `scripts/`: ModernZ (with local patches in `patches/`), thumbfast, playlistmanager and local scripts
  (bookmarks, favorites, A-B loops, render modes, Whisper subtitles, private folders, window and volume memory).
- `shaders/`: ArtCNN and CfL. `warm-up-artcnn.bat` precompiles them into `shader-cache/`.
- `fonts/`: ModernZ icons. `launcher/`: the Open-with launcher.

## Machine-only files (gitignored)

mpv writes these at runtime: `shader-cache/`, `screenshots/`, `watch_later/`, `volume.conf`,
`window-state.json`, `bookmarker.json`, `ab-loops.json`, `favorites.txt`.

`private-folders.txt` lists folders that get no watch history or resume data, one path per
line. It stays on this PC. Create it by hand on a new machine.
