# Shared manifest validation and native WinGet results.
function Read-WorkstationManifest {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Missing manifest: $Path" }
    $manifest = Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -ErrorAction Stop
    if ($manifest.schemaVersion -ne 2 -or $manifest.winget -isnot [array] -or !$manifest.winget.Count) {
        throw 'Expected a schemaVersion 2 manifest with a nonempty winget array.'
    }

    $seen = @{}
    foreach ($package in $manifest.winget) {
        $id = [string]$package.id
        if ([string]::IsNullOrWhiteSpace($package.name) -or $id -notmatch '^[A-Za-z0-9][A-Za-z0-9.+_-]*$') {
            throw "Invalid WinGet package name or ID in $Path."
        }
        if ($seen.ContainsKey($id)) { throw "Duplicate WinGet package ID: $id" }
        $seen[$id] = $true
        if ($package.PSObject.Properties['optional'] -and $package.optional -isnot [bool]) {
            throw "Expected a Boolean optional flag for $id."
        }
        if ($package.PSObject.Properties['management'] -and $package.management -notin 'winget', 'manual') {
            throw "Unsupported management value for $id."
        }
    }

    return $manifest
}

function Invoke-WorkstationWinGet {
    param([string]$Executable, [string[]]$Arguments)

    $ErrorActionPreference = 'Stop'
    $PSNativeCommandUseErrorActionPreference = $false
    try {
        $output = @(& $Executable @Arguments 2>&1)
        $code = $LASTEXITCODE
    } catch {
        return [pscustomobject]@{ Status = 'LaunchFailed'; Detail = $_.Exception.Message; Output = @() }
    }

    $status = switch ($code) {
        0                      { 'Succeeded' }
        0x8A150014             { 'NoMatch' }
        { $_ -in 0x8A150017, 0x8A15004D } { 'CatalogMissing' }
        { $_ -in 0x8A15002B, 0x8A15004F } { 'NoUpdate' }
        0x8A150010             { 'NoApplicableInstaller' }
        0x8A150061             { 'AlreadyInstalled' }
        {
            $_ -in 0x8A15000A, 0x8A15000B, 0x8A15000F, 0x8A150012, 0x8A150015,
                0x8A150018, 0x8A15001A, 0x8A150039, 0x8A15003B, 0x8A15003C, 0x8A15003E,
                0x8A15003F, 0x8A150044, 0x8A150045, 0x8A150046, 0x8A15004B
        }                      { 'SourceFailure' }
        {
            $_ -in 0x8A150008, 0x8A150040, 0x80072EE2, 0x80072EE7, 0x80072EFD,
                0x80072EFE, 0x80072F8F -or ($_ -band 0xFFFFFF00) -eq 0x80190100
        }                      { 'TransportFailure' }
        default                { 'Failed' }
    }

    return [pscustomobject]@{
        Status = $status
        Detail = "WinGet exit $code (0x$($code.ToString('X8')))"
        Output = $output
    }
}

function Get-WorkstationWinGet {
    $command = Get-Command winget -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (!$command) { throw 'WinGet was not found. Check Microsoft App Installer from a normal desktop shell.' }
    $probe = Invoke-WorkstationWinGet -Executable $command.Source -Arguments @('--version')
    if ($probe.Status -ne 'Succeeded') {
        throw "WinGet resolves to '$($command.Source)' but its version probe failed ($($probe.Detail)). Try from a normal desktop shell."
    }
    return $command.Source
}

function Format-WorkstationWinGetFailure {
    param([object]$Result, [string]$Operation)

    $reason = switch ($Result.Status) {
        'LaunchFailed'          { 'WinGet could not launch' }
        'SourceFailure'         { 'WinGet source failure' }
        'TransportFailure'      { 'WinGet network or download failure' }
        'NoApplicableInstaller' { 'WinGet found no applicable installer' }
        default                 { "WinGet $Operation failed" }
    }
    return "${reason}: $($Result.Detail)"
}
