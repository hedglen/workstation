# Preview-first deployment of the standalone PowerShell profile and theme.
[CmdletBinding()]
param(
    [switch]$Install,
    [switch]$Recover,
    [ValidateNotNullOrEmpty()]
    [string]$ProfileDirectory = (Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'PowerShell')
)
$ErrorActionPreference = 'Stop'
if ($Install -and $Recover) { throw 'Choose either -Install or -Recover.' }
$sourceProfile = Join-Path $PSScriptRoot 'profile.ps1'
$sourceTheme = Join-Path (Split-Path -Parent $PSScriptRoot) 'oh-my-posh\hedglab.omp.json'
$profileDir = [IO.Path]::GetFullPath($ProfileDirectory)
$themeDir = Join-Path $profileDir 'Workstation'
$backupRoot = Join-Path $profileDir '.workstation-profile-backups'
$files = [ordered]@{
    'Microsoft.PowerShell_profile.ps1' = @{
        Source = $sourceProfile
        Destination = Join-Path $profileDir 'Microsoft.PowerShell_profile.ps1'
    }
    'hedglab.omp.json' = @{
        Source = $sourceTheme
        Destination = Join-Path $themeDir 'hedglab.omp.json'
    }
}

function Assert-OrdinaryPath {
    param([string]$Path, [switch]$Directory)
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($item -and ($item.PSIsContainer -ne $Directory.IsPresent -or
        ($item.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
        throw "Refusing to use a link or unexpected path type: $Path"
    }
}

function Get-DeploymentHash {
    param([string]$Path)
    Assert-OrdinaryPath $Path
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        (Get-FileHash -LiteralPath $Path).Hash
    }
}

function Set-DeploymentFile {
    param([string]$Source, [string]$Destination, [string]$Snapshot)
    # Stage each replacement on the same volume as both live files.
    $copy = Join-Path $Snapshot ([guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [IO.File]::Copy($Source, $copy)
        if ([IO.File]::Exists($Destination)) {
            [IO.File]::Replace($copy, $Destination, [NullString]::Value)
        } else {
            [IO.File]::Move($copy, $Destination)
        }
    } finally {
        [IO.File]::Delete($copy)
    }
}

function Restore-PendingDeployment {
    param([string]$Journal)
    $snapshot = Split-Path -Parent $Journal
    Assert-OrdinaryPath $snapshot -Directory
    Assert-OrdinaryPath $Journal
    $records = Get-Content -LiteralPath $Journal -Raw | ConvertFrom-Json -AsHashtable

    # Verify every original and live file before restoring either destination.
    # Edits made after an interruption must be reviewed instead of overwritten.
    foreach ($name in $files.Keys) {
        $record = $records[$name]
        if (!$record -or $record.After -notmatch '^[0-9A-F]{64}$' -or
            ($record.Before -and $record.Before -notmatch '^[0-9A-F]{64}$')) {
            throw "Invalid recovery record for $name in $Journal"
        }
        $saved = Join-Path $snapshot $name
        if ((Get-DeploymentHash $saved) -ne $record.Before) {
            throw "Cannot recover: the original does not match its backup record: $saved"
        }
        $destination = $files[$name].Destination
        $current = Get-DeploymentHash $destination
        if ($current -ne $record.Before -and $current -ne $record.After) {
            throw "Cannot recover without overwriting changes to $destination. Original backup: $snapshot"
        }
    }

    foreach ($name in $files.Keys) {
        $destination = $files[$name].Destination
        $record = $records[$name]
        $current = Get-DeploymentHash $destination
        if ($current -eq $record.Before) { continue }
        if ($current -ne $record.After) {
            throw "Destination changed during recovery: $destination"
        }
        if ($record.Before) {
            Set-DeploymentFile -Source (Join-Path $snapshot $name) -Destination $destination -Snapshot $snapshot
        } else {
            [IO.File]::Delete($destination)
        }
        if ((Get-DeploymentHash $destination) -ne $record.Before) {
            throw "Recovery verification failed: $destination"
        }
    }
    [IO.File]::Move($Journal, (Join-Path $snapshot 'recovered.json'))
    Write-Host "Recovered profile and theme. Backup: $snapshot" -ForegroundColor Yellow
}

if (!$Recover) {
    foreach ($entry in $files.Values) {
        if (!(Test-Path -LiteralPath $entry.Source -PathType Leaf)) {
            throw "Missing source file: $($entry.Source)"
        }
        Write-Host "$($entry.Source) -> $($entry.Destination)"
    }
    if (!$Install) {
        Write-Host 'PREVIEW: no changes. Use -Install to deploy or -Recover to restore an interrupted pair.' -ForegroundColor Yellow
        return
    }
}

foreach ($directory in $profileDir, $themeDir, $backupRoot) {
    Assert-OrdinaryPath $directory -Directory
}
if ($Recover -and !(Test-Path -LiteralPath $backupRoot -PathType Container)) {
    Write-Host 'No interrupted PowerShell deployment found.'
    return
}
[void][IO.Directory]::CreateDirectory($backupRoot)
$lockPath = Join-Path $backupRoot 'install.lock'
Assert-OrdinaryPath $lockPath
$lock = [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
try {
    $pending = @(Get-ChildItem -LiteralPath $backupRoot -Directory -Force | ForEach-Object {
        $journal = Join-Path $_.FullName 'pending.json'
        if (Test-Path -LiteralPath $journal) { $journal }
    })
    if ($pending.Count -gt 1) { throw "Multiple interrupted deployments require review: $backupRoot" }
    if ($pending.Count) {
        Restore-PendingDeployment $pending[0]
    } elseif ($Recover) {
        Write-Host 'No interrupted PowerShell deployment found.'
    }
    if ($Recover) { return }

    $backupName = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ') + '-' + [guid]::NewGuid().ToString('N')
    $snapshot = Join-Path $backupRoot $backupName
    [void][IO.Directory]::CreateDirectory($snapshot)
    [void][IO.Directory]::CreateDirectory($themeDir)

    $records = [ordered]@{}
    foreach ($name in $files.Keys) {
        $entry = $files[$name]
        $original = Get-DeploymentHash $entry.Destination
        if ($original) {
            $saved = Join-Path $snapshot $name
            [IO.File]::Copy($entry.Destination, $saved)
            if ((Get-DeploymentHash $saved) -ne $original) {
                throw "Could not verify the original backup: $saved"
            }
        }
        $proposed = Join-Path $snapshot "$name.new"
        [IO.File]::Copy($entry.Source, $proposed)
        $records[$name] = @{ Before = $original; After = Get-DeploymentHash $proposed }
    }

    $tokens = $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile(
        (Join-Path $snapshot 'Microsoft.PowerShell_profile.ps1.new'), [ref]$tokens, [ref]$parseErrors
    )
    if ($parseErrors) { throw "The staged PowerShell profile is invalid: $($parseErrors[0].Message)" }
    Get-Content -LiteralPath (Join-Path $snapshot 'hedglab.omp.json.new') -Raw | ConvertFrom-Json | Out-Null

    $journal = Join-Path $snapshot 'pending.json'
    $manifest = Join-Path $snapshot 'journal.tmp'
    [IO.File]::WriteAllText($manifest, ($records | ConvertTo-Json -Depth 4))
    [IO.File]::Move($manifest, $journal)
    Write-Host "Original files and recovery record: $snapshot"
    try {
        foreach ($name in $files.Keys) {
            $destination = $files[$name].Destination
            if ((Get-DeploymentHash $destination) -ne $records[$name].Before) {
                throw "Destination changed while staging: $destination"
            }
            if ($records[$name].Before -ne $records[$name].After) {
                Set-DeploymentFile -Source (Join-Path $snapshot "$name.new") -Destination $destination -Snapshot $snapshot
            }
            if ((Get-DeploymentHash $destination) -ne $records[$name].After) {
                throw "Installation verification failed: $destination"
            }
        }
        [IO.File]::Move($journal, (Join-Path $snapshot 'installed.json'))
    } catch {
        $failure = $_
        try {
            Restore-PendingDeployment $journal
        } catch {
            throw "Installation failed: $($failure.Exception.Message) Recovery is pending: $journal. $($_.Exception.Message)"
        }
        throw $failure
    }
    Write-Host 'Profile and theme installed. Open a new PowerShell session to test.'
} finally {
    $lock.Dispose()
}
