# Update only the adaptive renderer and verified shader in the existing configuration.
[CmdletBinding()]
param(
    [switch]$Install,
    [string]$AssetRoot,
    [string]$MpvPath
)

$ErrorActionPreference = 'Stop'
$mode = if ($Install) { 'Install' } else { 'Preview' }
& (Join-Path $PSScriptRoot 'install.ps1') -Mode $mode -AdaptiveOnly -AssetRoot $AssetRoot -MpvPath $MpvPath
