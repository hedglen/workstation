# Workstation PowerShell 7 profile. Installed as an independent user-profile copy.
# No dot-sourcing from Git; no dependency on where the repository is checked out.
$workstationTheme = Join-Path $PSScriptRoot 'Workstation\hedglab.omp.json'
$workstationPosh = Get-Command oh-my-posh -CommandType Application -ErrorAction SilentlyContinue
if ($workstationPosh -and (Test-Path -LiteralPath $workstationTheme -PathType Leaf)) {
    $workstationPreviousPrompt = (Get-Item -LiteralPath Function:\prompt).ScriptBlock
    try {
        $workstationPoshInit = & {
            # An execution alias can resolve even when this shell cannot launch it.
            $ErrorActionPreference = 'Stop'
            $PSNativeCommandUseErrorActionPreference = $false
            $initOutput = & $workstationPosh.Source init pwsh --config $workstationTheme 2>$null
            if ($LASTEXITCODE -eq 0) {
                $initOutput -join [Environment]::NewLine
            }
        }
        if (-not [string]::IsNullOrWhiteSpace($workstationPoshInit)) {
            Invoke-Expression -Command $workstationPoshInit -ErrorAction Stop
        }
    } catch {
        if ($workstationPreviousPrompt -and (Get-Item -LiteralPath Function:\prompt).ScriptBlock -ne $workstationPreviousPrompt) {
            Set-Item -LiteralPath Function:\prompt -Value $workstationPreviousPrompt
        }
        Write-Verbose 'Oh My Posh initialization failed. Using the existing prompt.'
    }
}
$env:EDITOR = 'zed'

# Repo helpers are optional. They locate the canonical checkout when invoked,
# and have no effect at PowerShell startup when the repository is absent.
function Get-WorkstationRoot {
    # Prefer an explicit override, then the fresh-PC canonical path.
    $candidates = @($env:WORKSTATION_ROOT, (Join-Path $HOME 'workstation'))
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath (Join-Path $candidate 'apps.json'))) {
            return $candidate
        }
    }
    Write-Warning 'Workstation repo not found. Set WORKSTATION_ROOT or clone to $HOME\workstation.'
    return $null
}
function dots {
    $repo = Get-WorkstationRoot
    if ($repo) { Set-Location $repo }
}
function edit { & zed @args }
function apps-preview {
    $repo = Get-WorkstationRoot
    if ($repo) { & (Join-Path $repo 'install.ps1') }
}
function apps-check {
    $repo = Get-WorkstationRoot
    if ($repo) { & (Join-Path $repo 'install.ps1') -Validate -ContinueOnError }
}
function apps-install {
    $repo = Get-WorkstationRoot
    if ($repo) { & (Join-Path $repo 'install.ps1') -Install -ContinueOnError }
}
function workstation-update {
    $repo = Get-WorkstationRoot
    if ($repo) { & (Join-Path $repo 'maintenance\update.ps1') @args }
}
function dl {
    & yt-dlp @args
}
