# Workstation

Windows 11 configuration for the HEDGLEN workstation. The canonical checkout is `$HOME\workstation` on `master`. [The manifest](apps.json) records 37 exact WinGet catalog IDs. It distinguishes the standard applications, the optional Rio terminal, and the separately serviced PowerShell MSI.

## Fresh Windows setup

1. Bring Windows 11 and Microsoft App Installer up to date. Install the hardware-specific NVIDIA graphics, Corsair iCUE, and [JDS Labs USB audio drivers](https://jdslabs.com/support/) where applicable. Install Git for Windows and the **PowerShell 7.6 LTS MSI** to the standard `Program Files\PowerShell\7` directory. Select the 7.6 LTS MSI explicitly when bootstrapping. Microsoft Update or a manually approved 7.6 MSI update owns this runtime. [Microsoft PowerShell installation guide](https://learn.microsoft.com/en-us/powershell/scripting/install/installing-powershell-on-windows#install-the-msi-package)
2. Clone the configuration locally and run the preview from PowerShell 7.

   ```powershell
   git clone --branch master https://github.com/hedglen/workstation.git "$HOME\workstation"
   Set-Location "$HOME\workstation"
   .\install.ps1
   .\install.ps1 -Validate -ContinueOnError
   ```

3. Review the results before applying package changes. `-Install` applies the standard WinGet entries. Add `-IncludeOptional` to include Rio. Validation checks all catalog IDs. The package scripts report installed matches, catalog or source problems, and installation failures separately. Previews can run without App Installer.

   ```powershell
   .\install.ps1 -Install -ContinueOnError
   .\scripts\health.ps1
   ```

4. Apply the user configuration below, then run health checks again. Keep deployed configuration as ordinary files independent of the checkout.

## User configuration

### PowerShell and Git

```powershell
.\powershell\install.ps1           # Preview
.\powershell\install.ps1 -Install  # Back up and deploy the profile and prompt theme
```

Open a new PowerShell 7 window to load the deployed files. The profile keeps a plain prompt if Oh My Posh cannot launch. The optional `dots`, `apps-*`, `workstation-update`, and `dl` helpers use the Workstation checkout or the corresponding installed command. An interrupted deployment is recoverable with `powershell/install.ps1 -Recover`. Keep the installer’s backup snapshot until the new profile and theme are verified.

Set up Git identity on the target machine after reviewing `git/.gitconfig`. The home `.gitconfig` is the default global config. The current workstation has an existing link to the tracked file. Fresh machines can use a reviewed independent copy. Keep sign-in and credential storage with the installed Git credential helper.

### WezTerm, Rio, and Zed

- **WezTerm is the primary terminal.** On a fresh user profile, copy `wezterm/` to `$HOME\.config\wezterm`. It selects the standard PowerShell MSI when present and falls back to `pwsh.exe` on PATH. The Git tab and Workstation launch menu fall back to the home directory if the checkout is absent. The terminal uses **JetBrainsMono Nerd Font** with Consolas as a fallback.
- **Rio is the secondary experimental terminal.** Copy the three files from `rio/` to `$env:LOCALAPPDATA\rio` on a new profile. They carry the current palette, pane bindings, JetBrainsMono font, and `rio-cheats` helper. Rio’s configuration editor opens in **Zed**. `scripts/rio-doctor.ps1` previews by default. `-Apply` runs isolated WebGPU trials and prints a suggested setting after visual confirmation.
- **Zed** uses four portable files under `zed/`, copied to `$env:APPDATA\Zed` with the same relative layout. The theme is `themes/rio-neon-city.json`. Restore **Colored Zed Icons Theme** (`colored-zed-icons-theme`) and **CaskaydiaCove Nerd Font** for the configured terminal and icon appearance. The buffer uses Cascadia Code, with Fira Code and Consolas as fallbacks. Approve worktree trust per project when needed. The configured ACP agents require their own optional authentication.

Back up any existing settings before copying. Inspect a deployed symlink or junction and its target before replacing it with an ordinary file. Rio and Zed use a literal standard MSI path in their configuration. On a custom installation, replace their `program` setting with the verified executable path or `pwsh.exe` when that name resolves to the desired runtime. Codex retains its independent bundled runtime. Install the configured fonts separately for reliable icon glyphs. [Nerd Fonts downloads](https://www.nerdfonts.com/font-downloads)

### mpv and iCUE

```powershell
.\mpv-config\install.ps1 -Mode Diagnose
.\mpv-config\install.ps1 -Mode Stage
```

Stage builds an independent config with verified ModernZ, thumbfast, icon-font, and FSRCNNX assets. Test a local video with the executable from Diagnose and `--config-dir` set to the staged path. Confirm ModernZ, thumbnails, subtitles, resume, Scimitar controls, and **Ctrl+F8** (Auto / Reference) and **Ctrl+F9** (cycle modes) before activating it with `-Mode Install`. Existing `mpv.conf`, `input.conf`, local preferences and playback state are carried forward. The fresh configuration sets the volume ceiling to **200%**. An interrupted install supports `-Mode Recover`. The [mpv guide](mpv-config/README.md) covers backups, offline assets, and the shader-only path.

iCUE/Scimitar backups and restore are explicit, separate operations. Review the [Corsair guide](corsair/README.md) before restoring profiles or creating a backup commit.

## Software ownership

| Owner | Scope |
| --- | --- |
| Workstation `apps.json` and `maintenance/update.ps1` | Standard WinGet applications. Add `-IncludeOptional` for a reviewed Rio install or upgrade. |
| Microsoft Update or reviewed Microsoft 7.6 MSI | Authoritative desktop PowerShell. Its manifest entry documents the catalog ID and is reserved for manual servicing. The installed PowerShell MSIX remains in place pending separate review. |
| Windows Update, Microsoft Store, vendor and Steam channels | Windows and system components, Store-managed registrations, hardware drivers, and games or Steam-managed tools such as Lossless Scaling and YoloMouse. Record any overlapping application owner before scheduling changes. |
| Patch My PC and UniGetUI | Inventory and manually approved maintenance. Use the owning channel for each package and avoid automatic upgrades from multiple tools. |
| Manual | Adobe Creative Cloud and existing Adobe apps, NVIDIA App, Revo Uninstaller Pro Portable, application licenses and sign-ins, Nerd Fonts, Zed extensions, and any device-specific setup. |

Intentional combinations include PotPlayer with mpv, ShareX with Snipaste, and Google Drive, Proton Drive, pCloud, and OneDrive as applicable. Record their individual owners and data locations before adding them to the unattended baseline.

Existing Scoop tools are a separate, opt-in layer. The current workstation uses tools such as `bat`, `eza`, `fd`, `fzf`, `gh`, `glow`, `jq`, `ripgrep`, and `zoxide`. Record the bucket and tool list from the workstation when reproducing it. Git LFS, OpenSSH and credential helper ownership should be checked against Git for Windows before adding Scoop copies. The Rio quick sheet uses some of these optional commands.

### Decisions still open

| Live software or dependency | Decision before changing the manifest |
| --- | --- |
| WSL, PowerToys, AutoHotkey, Audirvana, development runtimes and SDKs | Decide which are intentional machine-specific tools. AutoHotkey currently serves a real logon shortcut. |
| Standalone FFmpeg variants, `yt-dlp`, Deno, and app-bundled codecs | Confirm which binary each media workflow uses. Separate command availability from package registration and preserve app-owned copies. |
| Store and desktop registrations for the same product | Decide which channel owns each application after confirming the active executable and shell integration. |
| Legacy .NET, VC++ redistributables, Store frameworks, hardware drivers and anti-cheat | Verify owners and dependent software before considering retirement. |
| Additional portable apps, including Sysinternals, Rufus and fre:ac | Decide which should be portable/manual exceptions and which belong in a baseline. |

## Maintenance and recovery

```powershell
.\maintenance\update.ps1                           # Preview exact IDs and source
.\maintenance\update.ps1 -Upgrade                   # Apply reviewed baseline updates
.\maintenance\update.ps1 -Upgrade -IncludeOptional  # Include Rio
```

`workstation-update` exposes the same workflow from the PowerShell profile. `-ContinueOnError` attempts the remaining apps after an individual failure when the source is usable. The legacy all-package boot task is disabled on the current PC. Review preview results before upgrading and keep the selected versions and source policy in the Workstation history.

Back up favorites, watch-later state, credentials, personal app data and licensing through each application or a separate recovery process. The repository scripts preserve local recovery snapshots but do not replace a device backup. The archive and detached tool directories may contain unique work and require their own review.

WinGet IDs have been checked against the local catalog. The script and recovery paths can be exercised in isolated fixtures. A clean Windows rebuild, interactive GPU rendering, and all vendor license and sign-in flows require separate verification.

The personal website is maintained separately. [HEDGLEN website repository](https://github.com/hedglen/hedglen.github.io)
