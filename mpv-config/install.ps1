# Make this folder mpv's live config: %APPDATA%\mpv becomes a junction to it.
# Preview by default. -Apply renames an existing AppData\mpv folder to a dated
# backup (never deletes it) and creates the junction. -Verify checks that mpv
# reads mpv.conf from here.
[CmdletBinding()]
param([switch]$Apply, [switch]$Verify)

$ErrorActionPreference = 'Stop'
$source = [IO.Path]::GetFullPath($PSScriptRoot)
$target = Join-Path $env:APPDATA 'mpv'

function Get-LinkState {
    $item = Get-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue
    if (-not $item) { return 'missing' }
    if ($item.LinkType -eq 'Junction' -or $item.LinkType -eq 'SymbolicLink') {
        $dest = [IO.Path]::GetFullPath(($item.Target | Select-Object -First 1))
        if ($dest.TrimEnd('\') -ieq $source.TrimEnd('\')) { return 'linked' }
        return "linked elsewhere: $dest"
    }
    return 'folder'
}

$state = Get-LinkState
Write-Host "mpv config source: $source"
Write-Host "AppData target:    $target ($state)"

if ($Apply) {
    if ($state -eq 'linked') {
        Write-Host 'Already linked. Nothing to do.' -ForegroundColor Green
    } else {
        if (Get-Process -Name 'mpv' -ErrorAction SilentlyContinue) {
            throw 'Close mpv before switching its config folder.'
        }
        if ($state -ne 'missing') {
            $backup = "$target.backup-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
            Rename-Item -LiteralPath $target -NewName (Split-Path -Leaf $backup)
            Write-Host "Previous config kept at: $backup"
        }
        New-Item -ItemType Junction -Path $target -Target $source | Out-Null
        Write-Host "Linked $target -> $source" -ForegroundColor Green
    }
} elseif (-not $Verify) {
    if ($state -eq 'linked') { Write-Host 'Already linked.' -ForegroundColor Green }
    else { Write-Host 'Preview only. Run with -Apply to link (the existing folder is backed up first).' -ForegroundColor Yellow }
}

if ($Verify) {
    # mpv is usually not on PATH here; fall back to the installer's location.
    $mpvExe = (Get-Command mpv -ErrorAction SilentlyContinue).Source
    if (-not $mpvExe) {
        $default = Join-Path $env:ProgramFiles 'MPV Player\mpv.exe'
        if (Test-Path -LiteralPath $default) { $mpvExe = $default }
    }
    if (-not $mpvExe) { throw 'mpv.exe not found on PATH or in Program Files\MPV Player.' }
    $log = Join-Path $env:TEMP "mpv-verify-$PID.log"
    # keep-open=no: mpv.conf sets keep-open=yes, which would leave this test running forever.
    & $mpvExe --idle=no --keep-open=no --vo=null --ao=null --frames=1 --log-file="$log" 'av://lavfi:testsrc=duration=1' 2>&1 | Out-Null
    $line = Select-String -LiteralPath $log -Pattern 'Reading config file .*mpv\.conf' | Select-Object -First 1
    Remove-Item -LiteralPath $log -ErrorAction SilentlyContinue
    if (-not $line) { throw 'mpv did not report reading an mpv.conf.' }
    Write-Host $line.Line.Trim()
    if ((Get-LinkState) -eq 'linked') { Write-Host "OK: mpv.conf resolves into $source" -ForegroundColor Green }
    else { Write-Warning "AppData\mpv is not linked to $source." }
}
