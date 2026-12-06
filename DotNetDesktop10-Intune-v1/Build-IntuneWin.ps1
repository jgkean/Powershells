#Requires -Version 5.1
<#
.SYNOPSIS
    Packages this folder into a .intunewin using Microsoft IntuneWinAppUtil.exe.

.NOTES
    Expects package-config.psd1, installer under Files\, and IntuneWinAppUtil.exe in the repo parent.
#>
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$packageFolder = Split-Path -Parent $PSCommandPath
$intuneDeployRoot = Split-Path -Parent $packageFolder
$packageName = Split-Path -Leaf $packageFolder
$config = Import-PowerShellDataFile (Join-Path $packageFolder 'package-config.psd1')
$setupFile = $config.SetupFile
$outputFolder = Join-Path $packageFolder 'Output'
$payload = Join-Path $packageFolder 'Files\windowsdesktop-runtime-10.0.15-win-x64.exe'
if (-not (Test-Path -LiteralPath $payload)) { throw "Installer not found: $payload" }
if (-not (Test-Path -LiteralPath (Join-Path $packageFolder $setupFile))) { throw "Setup file not found: $setupFile" }
$util = Join-Path $intuneDeployRoot 'IntuneWinAppUtil.exe'
if (-not (Test-Path $util)) { throw "IntuneWinAppUtil.exe not found at $util" }
if (Test-Path $outputFolder) {
    Get-ChildItem -Path $outputFolder -Force | Remove-Item -Recurse -Force
}
New-Item -ItemType Directory -Path $outputFolder -Force | Out-Null
& $util -c $packageFolder -s $setupFile -o $outputFolder -q
if ($LASTEXITCODE -ne 0) { throw "IntuneWinAppUtil.exe exited with code $LASTEXITCODE" }
$raw = Get-ChildItem -Path $outputFolder -Filter '*.intunewin' | Select-Object -First 1
$final = Join-Path $outputFolder "$packageName.intunewin"
if ($raw.FullName -ne $final) {
    if (Test-Path $final) { Remove-Item $final -Force }
    Move-Item -LiteralPath $raw.FullName -Destination $final -Force
}
Write-Host "Output: $final"
Write-Host ("Size  : {0} MB" -f [math]::Round((Get-Item $final).Length / 1MB, 1))
