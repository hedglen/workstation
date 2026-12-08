# Preview-first updates for the Workstation WinGet baseline.
[CmdletBinding()]
param([switch]$Upgrade, [switch]$ContinueOnError)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$root = Split-Path $PSScriptRoot -Parent
$manifest = Get-Content -LiteralPath (Join-Path $root 'apps.json') -Raw | ConvertFrom-Json

if ($Upgrade) {
    $winget = Get-Command winget -CommandType Application -ErrorAction SilentlyContinue
    if (-not $winget) { throw 'WinGet is required to apply updates.' }
}

$failed = @()
:packages foreach ($app in $manifest.winget) {
    $wingetArguments = @(
        'upgrade', '--id', $app.id, '--exact', '--source', 'winget',
        '--accept-source-agreements', '--accept-package-agreements', '--disable-interactivity'
    )
    if (-not $Upgrade) {
        Write-Host "[PREVIEW] winget $($wingetArguments -join ' ')"
        continue
    }

    & $winget.Source @wingetArguments
    $result = $LASTEXITCODE
    switch ($result) {
        0          { }
        0x8A15002B { Write-Host "[SKIP] $($app.name): no applicable update." }
        0x8A150014 { Write-Warning "$($app.name): WinGet found no matching installed package." }
        default    {
            $failed += "$($app.name): WinGet exit $result (0x$($result.ToString('X8')))."
            if (-not $ContinueOnError) { break packages }
        }
    }
}

if (-not $Upgrade) { Write-Host 'Preview only. Run with -Upgrade to attempt upgrades.' }
if ($failed.Count) {
    $failed | ForEach-Object { Write-Warning $_ }
    exit 1
}
