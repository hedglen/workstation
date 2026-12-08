# Workstation. Preview by default; never performs system tweaks.
[CmdletBinding()]
param(
    [switch]$Validate,
    [switch]$Install,
    [switch]$ContinueOnError,
    [switch]$IncludeOptional
)

$ErrorActionPreference = 'Stop'
if ($Validate -and $Install) { throw 'Choose either -Validate or -Install.' }
. (Join-Path $PSScriptRoot 'scripts/winget.ps1')
$manifest = Read-WorkstationManifest -Path (Join-Path $PSScriptRoot 'apps.json')
$mode = if ($Install) { 'INSTALL' } elseif ($Validate) { 'VALIDATE' } else { 'PREVIEW' }
Write-Host "Workstation | $mode" -ForegroundColor Cyan

$winget = $null
$completed = 0
$alreadyInstalled = 0
$failed = [System.Collections.Generic.List[string]]::new()
foreach ($package in $manifest.winget) {
    $id = $package.id
    $label = "$($package.name) ($id)"
    if (!$Validate) {
        if ($package.management -eq 'manual') {
            Write-Host "[MANUAL] $label. See README.md."
            continue
        }
        if ($package.optional -and !$IncludeOptional) {
            Write-Host "[OPTIONAL] $label. Use -IncludeOptional to select it."
            continue
        }
        if (!$Install) {
            Write-Host "[PREVIEW] $label"
            continue
        }
    }

    if (!$winget) { $winget = Get-WorkstationWinGet }
    $query = @('--id', $id, '--exact', '--source', 'winget', '--accept-source-agreements', '--disable-interactivity')
    if ($Validate) {
        $result = Invoke-WorkstationWinGet -Executable $winget -Arguments (@('show') + $query)
        $operation = 'catalog validation'
    } else {
        $result = Invoke-WorkstationWinGet -Executable $winget -Arguments (@('list') + $query)
        $operation = 'installed-package check'
        if ($result.Status -eq 'Succeeded') {
            # Redirected WinGet output is a table. Confirm a whole ID column before accepting a match.
            $idColumn = '(?m)^.+?[ \t]{2,}' + [regex]::Escape($id) + '[ \t]{2,}\S'
            if (($result.Output -join "`n") -match $idColumn) {
                $alreadyInstalled++
                Write-Host "[ALREADY INSTALLED] $label"
                continue
            }
            $failed.Add("$label - WinGet list succeeded without an exact installed-package row. Installation skipped.")
            if (!$ContinueOnError) { break }
            continue
        }
        if ($result.Status -eq 'NoMatch') {
            # Recheck installed state at action time to avoid upgrading an app installed after list.
            $result = Invoke-WorkstationWinGet -Executable $winget -Arguments (
                @('install') + $query + @('--accept-package-agreements', '--no-upgrade')
            )
            $operation = 'installation'
        }
    }

    if ($result.Status -eq 'Succeeded') {
        $completed++
        $status = if ($Validate) { 'VALID' } else { 'INSTALLED' }
        Write-Host "[$status] $label" -ForegroundColor Green
        if ($Install) { $result.Output | ForEach-Object { Write-Host $_ } }
        continue
    }
    if ($operation -eq 'installation' -and $result.Status -eq 'AlreadyInstalled') {
        $alreadyInstalled++
        Write-Host "[ALREADY INSTALLED] $label"
        continue
    }

    if ($result.Status -in 'NoMatch', 'CatalogMissing') {
        $reason = "Package ID or manifest missing from the WinGet catalog ($($result.Detail))"
    } else {
        $reason = Format-WorkstationWinGetFailure -Result $result -Operation $operation
    }
    $failed.Add("$label - $reason")
    $result.Output | Select-Object -Last 5 | ForEach-Object { Write-Host $_ }
    if (!$ContinueOnError -or $result.Status -in 'LaunchFailed', 'SourceFailure') { break }
}

Write-Host "Summary: $completed successes; $alreadyInstalled already installed; $($failed.Count) failures."
if (!$Validate -and !$Install) { Write-Host 'Preview only. No changes made.' -ForegroundColor Yellow }
if ($manifest.verifyPackageId) { Write-Host "Pending manual/package review: $($manifest.verifyPackageId -join ', ')" }
if ($failed.Count) {
    $failed | ForEach-Object { Write-Warning $_ }
    exit 1
}
exit 0
