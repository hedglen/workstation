# Preview-first updates for the Workstation WinGet baseline.
[CmdletBinding()]
param(
    [switch]$Upgrade,
    [switch]$ContinueOnError,
    [switch]$IncludeOptional
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'scripts/winget.ps1')
$manifest = Read-WorkstationManifest -Path (Join-Path $root 'apps.json')
$winget = $null
$failed = [System.Collections.Generic.List[string]]::new()

foreach ($app in $manifest.winget) {
    $label = "$($app.name) ($($app.id))"
    if ($app.management -eq 'manual') {
        Write-Host "[MANUAL] $label. See README.md."
        continue
    }
    if ($app.optional -and !$IncludeOptional) {
        Write-Host "[OPTIONAL] $label. Use -IncludeOptional to select it."
        continue
    }
    $wingetArguments = @(
        'upgrade', '--id', $app.id, '--exact', '--source', 'winget',
        '--accept-source-agreements', '--accept-package-agreements', '--disable-interactivity'
    )
    if (!$Upgrade) {
        Write-Host "[PREVIEW] winget $($wingetArguments -join ' ')"
        continue
    }

    if (!$winget) { $winget = Get-WorkstationWinGet }
    $result = Invoke-WorkstationWinGet -Executable $winget -Arguments $wingetArguments
    if ($result.Status -eq 'Succeeded') {
        Write-Host "[UPDATED] $label"
        $result.Output | ForEach-Object { Write-Host $_ }
        continue
    }
    if ($result.Status -in 'NoUpdate', 'AlreadyInstalled') {
        Write-Host "[NO APPLICABLE UPDATE] $label"
        continue
    }
    if ($result.Status -eq 'NoMatch') {
        Write-Warning "[NOT MATCHED] $label. WinGet found no matching installed package."
        continue
    }

    if ($result.Status -eq 'CatalogMissing') {
        $reason = "Package manifest missing from the WinGet catalog ($($result.Detail))"
    } else {
        $reason = Format-WorkstationWinGetFailure -Result $result -Operation 'upgrade'
    }
    $failed.Add("$label - $reason")
    $result.Output | Select-Object -Last 5 | ForEach-Object { Write-Host $_ }
    if (!$ContinueOnError -or $result.Status -in 'LaunchFailed', 'SourceFailure') { break }
}

if (!$Upgrade) { Write-Host 'Preview only. Run with -Upgrade to attempt upgrades.' }
if ($failed.Count) {
    $failed | ForEach-Object { Write-Warning $_ }
    exit 1
}
exit 0
