# Read-only Workstation checks. Version probes start neither an app UI nor an interactive shell.
[CmdletBinding()]
param()

$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $PSScriptRoot 'winget.ps1')

function Get-ExecutableCandidates {
    param([string]$Name, [string[]]$KnownPaths = @())

    @(
        Get-Command $Name -All -CommandType Application -ErrorAction SilentlyContinue |
            Select-Object -ExpandProperty Source
        $KnownPaths | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf }
    ) | Select-Object -Unique
}

function Invoke-VersionProbe {
    param([string]$Path, [string[]]$Arguments)

    $start = [System.Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $Path
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    foreach ($argument in $Arguments) { $start.ArgumentList.Add($argument) }

    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $start
    try {
        if (!$process.Start()) { return @{ Passed = $false; Detail = 'Could not start the process.' } }
        $output = $process.StandardOutput.ReadToEndAsync()
        $errors = $process.StandardError.ReadToEndAsync()
        if (!$process.WaitForExit(5000)) {
            if (!$process.HasExited) { $process.Kill($true) }
            return @{ Passed = $false; Detail = 'Version probe exceeded 5 seconds.' }
        }
        if (![System.Threading.Tasks.Task]::WaitAll(@($output, $errors), 1000)) {
            return @{ Passed = $false; Detail = 'Version probe output did not close.' }
        }
        if ($process.ExitCode -ne 0) {
            $errorLine = ($errors.Result -split '\r?\n' | Where-Object { $_.Trim() } | Select-Object -First 1)
            return @{ Passed = $false; Detail = "Exit $($process.ExitCode). $errorLine" }
        }
        $version = ($output.Result -split '\r?\n' | Where-Object { $_.Trim() } | Select-Object -First 1)
        return @{ Passed = $true; Detail = $version }
    } catch {
        return @{ Passed = $false; Detail = $_.Exception.GetBaseException().Message }
    } finally {
        $process.Dispose()
    }
}

function Test-Executable {
    param(
        [string]$Name,
        [string[]]$Candidates,
        [string[]]$Arguments = @('--version'),
        [string]$VersionPattern,
        [switch]$Optional
    )

    $failures = [System.Collections.Generic.List[string]]::new()
    foreach ($path in $Candidates) {
        $result = Invoke-VersionProbe -Path $path -Arguments $Arguments
        if ($result.Passed -and (!$VersionPattern -or $result.Detail -match $VersionPattern)) {
            $version = if ($result.Detail) { " | $($result.Detail)" }
            return [pscustomobject]@{ Check = $Name; Status = 'PASS'; Detail = "$path$version"; Path = $path }
        }
        $detail = if ($result.Passed) { "Unexpected version: $($result.Detail)" } else { $result.Detail }
        $failures.Add("$path - $detail")
    }

    $status = if (!$Optional) { 'FAIL' } elseif ($failures.Count) { 'WARN' } else { 'SKIP' }
    $detail = if ($failures.Count) { $failures -join ' | ' } else { 'No executable found.' }
    return [pscustomobject]@{ Check = $Name; Status = $status; Detail = $detail; Path = $null }
}

$checks = @(
    try {
        $manifest = Read-WorkstationManifest -Path (Join-Path $root 'apps.json')
        [pscustomobject]@{ Check = 'WinGet manifest'; Status = 'PASS'; Detail = "$($manifest.winget.Count) unique package IDs." }
    } catch {
        [pscustomobject]@{ Check = 'WinGet manifest'; Status = 'FAIL'; Detail = $_.Exception.Message }
    }
    foreach ($file in 'install.ps1', 'maintenance/update.ps1', 'powershell/profile.ps1', 'oh-my-posh/hedglab.omp.json',
        'wezterm/wezterm.lua', 'zed/settings.json', 'mpv-config/install.ps1', 'mpv-config/script-opts/modernz.conf') {
        $status = if (Test-Path -LiteralPath (Join-Path $root $file) -PathType Leaf) { 'PASS' } else { 'FAIL' }
        [pscustomobject]@{ Check = 'Repository file'; Status = $status; Detail = $file }
    }
)

$programFiles = [Environment]::GetFolderPath('ProgramFiles')
$localData = [Environment]::GetFolderPath('LocalApplicationData')
$desktopPwsh = Join-Path $programFiles 'PowerShell/7/pwsh.exe'
$desktopCandidate = @(if (Test-Path -LiteralPath $desktopPwsh -PathType Leaf) { $desktopPwsh })
$mpv = Test-Executable -Name 'mpv' -Candidates @(Get-ExecutableCandidates 'mpv' @(
    (Join-Path $programFiles 'MPV Player/mpv.com'), (Join-Path $programFiles 'MPV Player/mpv.exe')
)) -Arguments @('--no-config', '--version')
$checks += @(
    Test-Executable -Name 'Desktop PowerShell 7.6 MSI' -Candidates $desktopCandidate -Arguments @(
        '-NoLogo', '-NoProfile', '-NonInteractive', '-Version'
    ) -VersionPattern '^PowerShell 7\.6\.'
    Test-Executable -Name 'WinGet' -Candidates @(Get-ExecutableCandidates 'winget')
    Test-Executable -Name 'Oh My Posh' -Candidates @(Get-ExecutableCandidates 'oh-my-posh')
    Test-Executable -Name 'Git' -Candidates @(Get-ExecutableCandidates 'git' @((Join-Path $programFiles 'Git/cmd/git.exe')))
    Test-Executable -Name 'WezTerm' -Candidates @(Get-ExecutableCandidates 'wezterm' @(
        (Join-Path $programFiles 'WezTerm/wezterm.exe')
    )) -Arguments @('--skip-config', '--version')
    Test-Executable -Name 'Zed' -Candidates @(Get-ExecutableCandidates 'zed' @(
        (Join-Path $localData 'Programs/Zed/bin/zed.exe')
    ))
    Test-Executable -Name 'Rio (optional)' -Candidates @(Get-ExecutableCandidates 'rio' @(
        (Join-Path $programFiles 'Rio/rio.exe')
    )) -Optional
    $mpv
)

Write-Host "Current PowerShell: $($PSVersionTable.PSVersion) in $PSHOME"
$checks | Format-Table Status, Check, Detail -AutoSize -Wrap | Out-Host

if ($mpv.Path) {
    $file = Get-Item -LiteralPath $mpv.Path -Force -ErrorAction SilentlyContinue
    $actualPath = if ($file.LinkType -eq 'SymbolicLink') { $file.ResolveLinkTarget($true).FullName } else { $mpv.Path }
    $portable = Join-Path (Split-Path -Parent $actualPath) 'portable_config'
    if (Test-Path -LiteralPath $portable) {
        Write-Warning "mpv uses its portable configuration at $portable."
    } else {
        Write-Host "mpv AppData config exists: $(Test-Path -LiteralPath (Join-Path $env:APPDATA 'mpv') -PathType Container)"
    }
}
if ($checks.Status -contains 'FAIL') { exit 1 }
