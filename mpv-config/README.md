# mpv for Workstation

**Windows 11 / 4K HDR OLED / NVIDIA / ModernZ**, built from the tested `gpu-next` + D3D11VA playback baseline. The repository provides the complete reproducible configuration.

## Configuration features

- `gpu-next`, `gpu-api=auto`, `hwdec=auto-safe`. Windows HDR remains enabled in Windows Settings; no HDR switching utility or forced 400-nit target.
- ModernZ: near-black chrome, vivid purple accent, Fluent icons. thumbfast: 320×180 seek previews.
- Only a requested local file is opened (`autocreate-playlist=no`). Explicit favorites playlist remains available on Scimitar button 4.
- Resume per-file viewing position, globally remember volume/mute (default maximum 200%).
- English audio preferred, stereo PCM to headphones/DAC; properly flagged forced English subtitles selected automatically, full English subtitles not selected by default.
- Keyboard, mouse, and 12 Scimitar button assignments, including Num Lock on/off variants.

## Adaptive rendering (automatic)

The adaptive Lua script selects rendering settings from coded dimensions, HDR transfer and frame rate. It uses the lightweight FSRCNNX 2x shader for SDR SD/720p up to 60 fps and 1080p up to 30 fps. Higher resolution, HDR and faster 1080p use conventional scaling. Mild debanding is enabled on SDR SD/720p; higher resolutions preserve source grain. Unknown transfer metadata conservatively disables automatic shader/debanding. HDR output and hardware decoding remain unchanged.

- Ctrl+F8: Auto / Reference (restore original rendering settings).
- Ctrl+F9: cycle Auto, Reference, Restoration (stronger SDR debanding), Performance (bilinear scaling).
- Modes persist within the session; a new mpv process starts in Auto.

### Upgrade an existing working installation

Close mpv, then run:

~~~powershell
git -C "$HOME\workstation" pull --ff-only origin master
& "$HOME\workstation\mpv-config\install-upscaling.ps1" -Install
~~~

This updates the adaptive script and the verified FSRCNNX shader. The existing preferences, ModernZ and runtime files are kept, and the installer prints the complete previous-config backup. The adaptive script takes precedence over the legacy Ctrl+F8 binding. Fresh installs include both assets.

Use Shift+i or i to inspect playback stats and dropped frames. These are conservative heuristics, not a guarantee of ideal image quality or real-time performance; Windows/GPU playback validation is still required.

## Safe staging and installation

The main workstation WinGet installer installs `shinchiro.mpv`. This separate script stages configuration and upstream ModernZ/thumbfast/FSRCNNX assets; it does not install mpv, FFmpeg, yt-dlp, alter PATH, or modify file associations.

```powershell
cd "$HOME\workstation\mpv-config"
.\install.ps1 -Mode Diagnose   # Inspect mpv executable locations and overrides
.\install.ps1                  # Preview (no changes)
.\install.ps1 -Mode Stage      # Create independent test config on Desktop
```

The staging script prints a folder path. **Stage is not an active installation**; Preview and Stage do not update AppData or change which config normal mpv playback uses. Test it with the video of your choice:

```powershell
mpv --config-dir="C:\path\printed\by\staging" "D:\Media\video.mkv"
```

After testing ModernZ, thumbnails, subtitles, favorites, Scimitar controls and resume, close mpv and choose the intended AppData installation.

~~~powershell
.\install.ps1 -Mode Diagnose
.\install.ps1 -Mode Install
~~~

When more than one executable is present, use its full path with `-MpvPath`. A `portable_config` beside that executable takes priority over AppData. Select the executable that uses AppData or review the portable config separately. The installer preserves existing portable directories.

Install checks that the chosen executable launches and verifies asset hashes before changing the active directory. If `%APPDATA%\mpv` exists, the installer clones it, retains `mpv.conf`, `input.conf`, local script options and other files, then swaps the candidate on the same volume. The previous directory is kept as `%APPDATA%\mpv.backup.<timestamp>`. The staged configuration keeps existing subtitle preferences, bindings, favorites, volume and watch-later state. The default template and volume persistence support the 200% maximum.

If an interruption leaves `%APPDATA%\mpv.install-pending`, close mpv and run `-Mode Recover`. It restores the old configuration if activation did not finish, or finishes archiving the original if the candidate was already promoted. Partial staging files are kept for inspection. To roll back a completed deployment, close mpv, move the current directory to a distinct backup and rename the chosen backup directory to `mpv`.

## Dependencies

Downloaded on staging or installation. ModernZ/thumbfast are pinned to upstream Git commits; FSRCNNX uses its upstream 1.1 release:

- ModernZ `579897e8c974c380caa5017dc7b27a69123c1333` (`modernz.lua`, `modernz-icons.ttf`), https://github.com/Samillion/ModernZ
- thumbfast `0f711de3138c9bd6718209d819ac54022c23ded2` (`thumbfast.lua`), https://github.com/po5/thumbfast
- FSRCNNX 1.1 `FSRCNNX_x2_8-0-4-1.glsl`, https://github.com/igv/FSRCNN-TensorFlow/releases/tag/1.1

Stage and Install verify SHA-256 against the pinned bytes. For offline use, pass -AssetRoot with the files under scripts/modernz.lua, fonts/modernz-icons.ttf, scripts/thumbfast.lua, and shaders/FSRCNNX_x2_8-0-4-1.glsl. The same hashes apply to downloaded and local files. -StageDirectory selects a new isolated test location. The upstream projects retain their licenses.

## Mouse and Scimitar controls

| Button | Action | iCUE assignment |
|---|---|---|
| Left-click | Play/pause | Mouse left |
| Right-click | Player menu | Mouse right |
| Middle-click | Quit | Mouse middle |
| Wheel up/down | Volume ±2 | Wheel |
| 1 | Fullscreen | KP7 |
| 2 | Previous video | KP8 |
| 3 | Next video | KP9 |
| 4 | Open favorites | KP4 |
| 5 | Previous frame | KP5 |
| 6 | Next frame | KP6 |
| 7 | Mute | KP1 |
| 8 | Reset A-B loop | KP2 |
| 9 | Set A point | KP3 |
| 10 | Pause and minimize | KP0 |
| 11 | Toggle file loop | F10 |
| 12 | Set B point | F11 |

Additional mappings: Ctrl+2/3 (previous/next chapter), Ctrl+4 (add favorite), Alt+4 (remove favorite). Those modifiers mean Ctrl/Alt held while using the actual side button, not keyboard number keys.

Buttons 9, 11, and 12 use KP3, F10, and F11 respectively.

The favorites removal menu uses mpv's native `mp.input.select`, not uosc. The A-B and boss key scripts use direct forced bindings. No automatic directory playlist is loaded. If Scimitar input differs due to iCUE, adjust the keyboard mappings in `input.conf`.

## Notes and caveats

- Some videos have no forced subtitle track or incorrectly flag it, in which case manual selection with `s` is needed. If the selected subtitle behavior varies with audio language, inspect the track flags.
- The `favorites.txt`, `volume.conf`, and `watch_later/` data files are local runtime state, not Git-tracked. The install backup can retain prior runtime state for manual migration.
- The new audio setup decodes multichannel audio to stereo PCM; it does **not** bitstream Dolby Atmos to the Element IV.
- Automatic shader selection is enabled. No automatic Windows HDR toggling, GIF/clip export, standalone FFmpeg, SponsorBlock, or yt-dlp integration.
- This configuration works on the current PC. A **fresh-PC rebuild remains untested**; run `-Mode Stage` and validate controls before installing.
