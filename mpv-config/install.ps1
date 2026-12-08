# Preview-first mpv configuration deployment. Leaves PATH and file associations alone.
[CmdletBinding()]
param(
    [ValidateSet('Preview','Stage','Install','Diagnose','Recover')]
    [string]$Mode = 'Preview',
    [string]$AssetRoot,
    [string]$StageDirectory,
    [string]$MpvPath,
    [switch]$AdaptiveOnly
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$target = Join-Path ([IO.Path]::GetFullPath($env:APPDATA)) 'mpv'
$pending = "$target.install-pending"
$original = Join-Path $pending 'original'
$lockPath = "$target.install.lock"

if ($StageDirectory -and $Mode -ne 'Stage') {
    throw '-StageDirectory requires -Mode Stage.'
}
if ($AdaptiveOnly -and $Mode -eq 'Stage') {
    throw 'Stage creates a complete independent configuration. Omit -AdaptiveOnly.'
}

# Immutable Git revisions and the 1.1 release artifact, verified against SHA-256.
$modernzCommit = '579897e8c974c380caa5017dc7b27a69123c1333'
$thumbfastCommit = '0f711de3138c9bd6718209d819ac54022c23ded2'
$shader = @{
    Path = 'shaders/FSRCNNX_x2_8-0-4-1.glsl'
    Url = 'https://github.com/igv/FSRCNN-TensorFlow/releases/download/1.1/FSRCNNX_x2_8-0-4-1.glsl'
    SHA256 = 'E800DBC5C1C95185CC82216C597724533FF5F2880179F256EEF600F03E8DC2AE'
}
$assets = @(
    @{
        Path = 'scripts/modernz.lua'
        Url = "https://raw.githubusercontent.com/Samillion/ModernZ/$modernzCommit/modernz.lua"
        SHA256 = '6F622F138931A0B3B019FD17FB7D85FEBF0D0B733948A814AB54EC1C40ED2268'
    }
    @{
        Path = 'fonts/modernz-icons.ttf'
        Url = "https://raw.githubusercontent.com/Samillion/ModernZ/$modernzCommit/modernz-icons.ttf"
        SHA256 = '5033B84D569502538968C6F23B0859BDA790EED85C10E419B0759537EC60A016'
    }
    @{
        Path = 'scripts/thumbfast.lua'
        Url = "https://raw.githubusercontent.com/po5/thumbfast/$thumbfastCommit/thumbfast.lua"
        SHA256 = 'A3D08E71EAE8B892F6CD39F9593EA219768E709312D176BCA883841B156448BF'
    }
    $shader
)
$preferences = @('mpv.conf', 'input.conf', 'script-opts/modernz.conf', 'script-opts/thumbfast.conf')
$tracked = $preferences + @(
    'scripts/ab-loop-manager.lua', 'scripts/boss-key.lua', 'scripts/adaptive-render.lua',
    'scripts/favorites.lua', 'scripts/remember-volume.lua'
)
if ($AdaptiveOnly) {
    $tracked = @('scripts/adaptive-render.lua')
    $assets = @($shader)
}

function Test-PlainPath($Path, [switch]$Directory) {
    try { $attributes = [IO.File]::GetAttributes($Path) }
    catch [IO.FileNotFoundException] { return $false }
    catch [IO.DirectoryNotFoundException] { return $false }

    if ($attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "Refusing to deploy through a junction or symlink: $Path"
    }
    if ([bool]($attributes -band [IO.FileAttributes]::Directory) -ne $Directory.IsPresent) {
        throw "Unexpected file or directory type: $Path"
    }
    return $true
}

function Assert-PlainDirectoryChain($Path) {
    while ($Path) {
        [void](Test-PlainPath $Path -Directory)
        $Path = [IO.Path]::GetDirectoryName($Path)
    }
}

function Get-ConfigFingerprint($Path) {
    $files = @(Get-ChildItem -LiteralPath $Path -Force -Recurse |
        Sort-Object FullName)
    foreach ($file in $files) {
        [void](Test-PlainPath $file.FullName -Directory:$file.PSIsContainer)
        $relative = [IO.Path]::GetRelativePath($Path, $file.FullName)
        if ($file.PSIsContainer) {
            "$relative/"
        } else {
            "$relative : $((Get-FileHash -LiteralPath $file.FullName).Hash)"
        }
    }
}

function Get-MpvExecutable {
    if ($MpvPath) {
        $exe = Get-Item -LiteralPath $MpvPath -Force
        if ($exe.PSIsContainer -or $exe.Name -notmatch '^mpv\.(exe|com)$') {
            throw '-MpvPath must point to mpv.exe or mpv.com.'
        }
        return $exe.FullName
    }

    $paths = @(
        Get-Command mpv -All -CommandType Application -ErrorAction SilentlyContinue |
            Where-Object Source -Match '(?i)mpv\.(exe|com)$' |
            Select-Object -ExpandProperty Source
        $programFiles = @($env:ProgramFiles, [Environment]::GetEnvironmentVariable('ProgramFiles(x86)'))
        foreach ($directory in $programFiles | Where-Object { $_ } | Select-Object -Unique) {
            foreach ($name in 'mpv.com', 'mpv.exe') {
                $path = Join-Path $directory "MPV Player/$name"
                if ([IO.File]::Exists($path)) { $path }
            }
        }
    )
    $paths | Select-Object -Unique
}

function Get-PortableOverride($Executables) {
    $paths = foreach ($exe in $Executables) {
        $entry = Get-Item -LiteralPath $exe -Force -ErrorAction SilentlyContinue
        foreach ($path in @($exe, $entry.ResolvedTarget) | Where-Object { $_ }) {
            $portable = Join-Path (Split-Path -Parent $path) 'portable_config'
            if (Get-Item -LiteralPath $portable -Force -ErrorAction SilentlyContinue) { $portable }
        }
    }
    $paths | Select-Object -Unique
}

function Assert-MpvClosed {
    if (Get-Process -Name 'mpv','mpv.net' -ErrorAction SilentlyContinue) {
        throw 'Close mpv before changing its AppData configuration.'
    }
}

function Assert-MpvLaunch($Executable) {
    $info = [Diagnostics.ProcessStartInfo]::new($Executable)
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.ArgumentList.Add('--no-config')
    $info.ArgumentList.Add('--version')
    $probe = [Diagnostics.Process]::Start($info)
    try {
        $output = $probe.StandardOutput.ReadToEndAsync()
        $errors = $probe.StandardError.ReadToEndAsync()
        if (-not $probe.WaitForExit(10000)) {
            $probe.Kill()
            throw "Timed out starting $Executable with --version."
        }
        if (![Threading.Tasks.Task]::WaitAll(@($output, $errors), 1000)) {
            throw "Version probe output did not close for $Executable."
        }
        if ($probe.ExitCode -ne 0 -or ($output.Result + $errors.Result) -notmatch '(?m)^\s*mpv\s+(?:v)?\d') {
            throw "$Executable did not return a recognizable mpv version (exit $($probe.ExitCode))."
        }
    } finally { $probe.Dispose() }
}

function New-StagedConfig($Stage) {
    [void][IO.Directory]::CreateDirectory($Stage)
    if ($Mode -eq 'Install' -and (Test-PlainPath $target -Directory)) {
        if (Get-ChildItem -LiteralPath $target -Force -Recurse |
            Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint } |
            Select-Object -First 1) {
            throw "Refusing to clone linked entries inside $target."
        }
        foreach ($item in Get-ChildItem -LiteralPath $target -Force) {
            Copy-Item -LiteralPath $item.FullName -Destination $Stage -Recurse -Force
        }
    }
    foreach ($relative in $tracked) {
        $dest = Join-Path $Stage $relative
        if ($preferences -contains $relative -and (Test-PlainPath $dest)) { continue }
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $dest))
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot $relative) -Destination $dest -Force
    }
    foreach ($asset in $assets) {
        $dest = Join-Path $Stage $asset.Path
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $dest))
        if ($AssetRoot) {
            $source = Join-Path $AssetRoot $asset.Path
            if (-not (Test-PlainPath $source)) { throw "Missing verified-bundle file: $source" }
            Copy-Item -LiteralPath $source -Destination $dest -Force
        } else {
            Write-Host "Downloading $($asset.Path)..."
            Invoke-WebRequest -Uri $asset.Url -OutFile $dest -TimeoutSec 60
        }
        if ((Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash -ne $asset.SHA256) {
            throw "SHA-256 mismatch for $($asset.Path). Expected $($asset.SHA256)."
        }
    }
}

function Get-UniqueSuffix {
    (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '-' + [guid]::NewGuid().ToString('N').Substring(0,8)
}

function Complete-Deployment {
    if (Test-PlainPath $original -Directory) {
        if (Test-PlainPath $target -Directory) {
            $backup = "$target.backup.$(Get-UniqueSuffix)"
            [IO.Directory]::Move($original, $backup)
            Write-Host "Previous configuration backed up: $backup"
        } else {
            [IO.Directory]::Move($original, $target)
            Write-Host "Restored previous configuration: $target"
        }
    }
    if (Get-ChildItem -LiteralPath $pending -Force | Select-Object -First 1) {
        $recovered = "$target.install-interrupted.$(Get-UniqueSuffix)"
        [IO.Directory]::Move($pending, $recovered)
        Write-Host "Unactivated staging files kept at: $recovered"
    } else {
        [IO.Directory]::Delete($pending)
    }
}

if ($Mode -in 'Diagnose','Preview','Install') {
    $executables = @(Get-MpvExecutable)
    $overrides = @(Get-PortableOverride $executables)
    if ($overrides.Count) {
        Write-Warning 'A portable_config overrides AppData for the corresponding executable.'
        $overrides | ForEach-Object { Write-Host "  $_" }
    }
}
if ($Mode -eq 'Diagnose') {
    Write-Host 'mpv candidates in priority order (PATH, then known install location):'
    $executables | ForEach-Object { Write-Host "  $_" }
    if (-not $executables.Count) { Write-Warning 'No mpv executable was detected.' }
    Write-Host "AppData config: $target (exists: $(Test-Path -LiteralPath $target -PathType Container))"
    if (Test-Path -LiteralPath $pending) { Write-Warning 'Pending deployment found. Use -Mode Recover.' }
    return
}
if ($Mode -eq 'Preview') {
    Write-Host "Preview: $($tracked.Count) tracked files, $($assets.Count) verified upstream assets."
    Write-Host "Install keeps existing preferences and state, and backs up $target."
    Write-Host 'Use -Mode Diagnose for executable discovery and -Mode Stage for independent testing.'
    return
}
if ($Mode -eq 'Stage') {
    if (-not $StageDirectory) {
        $StageDirectory = Join-Path ([Environment]::GetFolderPath('Desktop')) "mpv-modernz-test-$(Get-UniqueSuffix)"
    }
    $dest = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($StageDirectory))
    foreach ($activePath in $target, $pending) {
        if ($dest -eq $activePath -or $dest.StartsWith("$activePath$([IO.Path]::DirectorySeparatorChar)", [StringComparison]::OrdinalIgnoreCase)) {
            throw 'Stage must stay outside the live and pending installation directories.'
        }
    }
    Assert-PlainDirectoryChain (Split-Path -Parent $dest)
    if (Test-PlainPath $dest -Directory) { throw "Stage destination already exists: $dest" }
    $stage = "$dest.pending.$(Get-UniqueSuffix)"
    try {
        New-StagedConfig $stage
        [IO.Directory]::Move($stage, $dest)
    } catch {
        if ([IO.Directory]::Exists($stage)) { Write-Warning "Incomplete staged files kept at: $stage" }
        throw
    }
    Write-Host "Staged test config: $dest"
    Write-Host 'Launch mpv with --config-dir="<staged directory>" and a test video.'
    return
}

Assert-PlainDirectoryChain (Split-Path -Parent $target)
[void](Test-PlainPath $lockPath)
$lock = [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
try {
    Assert-MpvClosed
    $hasTarget = Test-PlainPath $target -Directory
    $hasPending = Test-PlainPath $pending -Directory
    if ($Mode -eq 'Recover') {
        if ($hasPending) { Complete-Deployment } else { Write-Host 'No pending mpv deployment.' }
        return
    }
    if ($hasPending) { throw 'Resolve the previous mpv deployment with -Mode Recover before installing.' }
    if (-not $executables.Count) { throw 'Could not find mpv. Run -Mode Diagnose or specify -MpvPath.' }
    if ($overrides.Count) { throw 'Resolve the portable override or select the intended AppData executable with -MpvPath.' }
    if ($AdaptiveOnly -and (-not $hasTarget -or -not (Test-PlainPath (Join-Path $target 'mpv.conf')))) {
        throw 'An existing AppData mpv.conf is required for an adaptive-only update.'
    }
    Assert-MpvLaunch $executables[0]
    $stage = Join-Path $pending 'config'
    $before = @(if ($hasTarget) { Get-ConfigFingerprint $target })
    try {
        New-StagedConfig $stage
        Assert-MpvClosed
        if ($hasTarget) {
            $current = @(Get-ConfigFingerprint $target)
            if (($before -join [char]10) -cne ($current -join [char]10)) {
                throw 'Active mpv files changed during staging. Review the current files before retrying.'
            }
            [IO.Directory]::Move($target, $original)
        }
        [IO.Directory]::Move($stage, $target)
        Complete-Deployment
    } catch {
        if ([IO.Directory]::Exists($pending)) {
            try { Complete-Deployment }
            catch { Write-Warning "Keep $pending and run -Mode Recover after resolving the filesystem error." }
        }
        throw
    }
    Write-Host "Installed configuration: $target"
} finally { $lock.Dispose() }
