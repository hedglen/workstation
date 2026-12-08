# Preview or test Rio rendering in independent configuration directories.
[CmdletBinding()]
param(
    [ValidateRange(1, 60)]
    [int]$SurviveSeconds = 5,
    [switch]$Apply,
    [string]$RioPath
)

$ErrorActionPreference = 'Stop'

if ($RioPath) {
    $rio = Get-Item -LiteralPath $RioPath
    if ($rio.PSIsContainer -or $rio.Extension -ne '.exe') { throw 'Supply a Rio executable.' }
    $executable = $rio.FullName
} else {
    $executable = (Get-Command rio.exe -CommandType Application -ErrorAction SilentlyContinue)?.Source
    if (-not $executable) {
        $executable = @(
            (Join-Path $env:ProgramFiles 'Rio/rio.exe')
            (Join-Path $env:LOCALAPPDATA 'Programs/rio/rio.exe')
        ) | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
    }
}
if (-not $executable) { throw 'Rio was not found. Use -RioPath for a portable installation.' }

# Windows Rio uses WebGPU. These options test its default adapter selection,
# low-power preference and CPU renderer without trying native Mac/Linux backends.
$trials = [ordered]@{
    default  = @('backend = "Webgpu"')
    lowPower = @('backend = "Webgpu"', 'performance = "Low"')
    software = @('backend = "Webgpu"', 'use-cpu = true')
}

Write-Host "Rio executable: $executable"
if (-not $Apply) {
    Write-Host "Preview only. -Apply tests WebGPU: $($trials.Keys -join ', ')."
    Write-Host 'Each test uses a separate config and log directory. Your active config stays in use by your other windows.'
    return
}

$run = Join-Path ([IO.Path]::GetTempPath()) ('workstation-rio-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $run | Out-Null
Write-Host "Diagnostic files: $run"

foreach ($trial in $trials.GetEnumerator()) {
    $trialDirectory = Join-Path $run $trial.Key
    New-Item -ItemType Directory -Path $trialDirectory | Out-Null
    @('[renderer]') + $trial.Value + @('', '[developer]', 'log-level = "DEBUG"', 'enable-log-file = true') |
        Set-Content -LiteralPath (Join-Path $trialDirectory 'config.toml') -Encoding utf8

    $process = $null
    try {
        $process = Start-Process -FilePath $executable -ArgumentList '--title', "Rio-doctor-$($trial.Key)" `
            -WorkingDirectory $trialDirectory -Environment @{ RIO_CONFIG_HOME = $trialDirectory } `
            -RedirectStandardOutput (Join-Path $trialDirectory 'stdout.txt') `
            -RedirectStandardError (Join-Path $trialDirectory 'stderr.txt') -PassThru
        if ($process.WaitForExit($SurviveSeconds * 1000)) {
            Write-Warning "$($trial.Key) exited with code $($process.ExitCode)."
            continue
        }
        $answer = Read-Host "Did the $($trial.Key) Rio window render correctly? [y/N]"
        if ($answer -match '^(y|yes)$') {
            Write-Host "Confirmed $($trial.Key). Suggested renderer settings:"
            $trial.Value | Write-Host
            return
        }
    } catch {
        Write-Warning "$($trial.Key): $($_.Exception.Message)"
    } finally {
        if ($process) {
            try {
                if (-not $process.HasExited) {
                    if (-not $process.CloseMainWindow() -or -not $process.WaitForExit(2000)) {
                        $process.Kill()
                        $process.WaitForExit()
                    }
                }
            } finally {
                $process.Dispose()
            }
        }
    }
}

Write-Warning "No working configuration was confirmed. Retained trial configs and logs in $run."
exit 1
