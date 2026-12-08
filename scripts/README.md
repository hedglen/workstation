# Workstation scripts

- `health.ps1` checks the manifest and launches version probes for actual executables. A blocked WindowsApps alias is reported as a failed launch. Run from a normal desktop shell to check WinGet and Oh My Posh if Codex restricts activation.
- `rio-doctor.ps1` previews by default. `-Apply` starts isolated WebGPU trials with a separate `RIO_CONFIG_HOME`, captures logs, and asks whether a test window rendered. Each test closes its own process. Existing windows and the active config are kept.
- `winget.ps1` contains the manifest parser and WinGet result handling used by the installer, updater and health check.

The manifest covers Windows baseline applications. Scoop and project-specific toolchains are separate setup work.
