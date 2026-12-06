#Requires -Version 5.1
<#
.SYNOPSIS
    Builds <AppName>-Intune-vN.intunewin for a Chocolatey-backed app (scripts only, no PSADT).
#>

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$packageFolder    = Split-Path -Parent $PSCommandPath
$intuneDeployRoot = Split-Path -Parent $packageFolder
$packageName      = Split-Path -Leaf $packageFolder
$config           = Import-PowerShellDataFile (Join-Path $packageFolder 'package-config.psd1')
$setupFile        = $config.SetupFile
$outputFolder     = Join-Path $packageFolder 'Output'

$util = Join-Path $intuneDeployRoot 'IntuneWinAppUtil.exe'
if (-not (Test-Path $util)) {
    $util = Join-Path $env:TEMP 'IntuneWinAppUtil.exe'
    if (-not (Test-Path $util)) {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri 'https://github.com/microsoft/Microsoft-Win32-Content-Prep-Tool/raw/master/IntuneWinAppUtil.exe' `
            -OutFile $util -UseBasicParsing
    }
}

foreach ($required in @($setupFile, 'choco-package.psd1', 'Install-ChocoApp.ps1')) {
    if (-not (Test-Path (Join-Path $packageFolder $required))) {
        throw "Required file missing: $required"
    }
}
if (-not (Get-ChildItem -Path $packageFolder -Filter 'Detect-*.ps1' -ErrorAction SilentlyContinue)) {
    throw 'Detection script Detect-*.ps1 not found.'
}

if (-not (Test-Path $outputFolder)) {
    New-Item -ItemType Directory -Path $outputFolder -Force | Out-Null
} else {
    Get-ChildItem -Path $outputFolder -Filter '*.intunewin' -ErrorAction SilentlyContinue | Remove-Item -Force
}

Write-Host "Building .intunewin for: $packageName" -ForegroundColor Cyan
Write-Host "  Setup : $setupFile"

& $util -c $packageFolder -s $setupFile -o $outputFolder -q
if ($LASTEXITCODE -ne 0) {
    throw "IntuneWinAppUtil.exe exited with code $LASTEXITCODE"
}

$rawOutput   = Get-ChildItem -Path $outputFolder -Filter '*.intunewin' | Select-Object -First 1
$finalOutput = Join-Path $outputFolder "$packageName.intunewin"
if ($rawOutput.FullName -ne $finalOutput) {
    if (Test-Path $finalOutput) { Remove-Item $finalOutput -Force }
    Move-Item -Path $rawOutput.FullName -Destination $finalOutput -Force
}

Write-Host ""
Write-Host "Output: $finalOutput" -ForegroundColor Green
Write-Host "Size  : $([math]::Round((Get-Item $finalOutput).Length / 1KB, 1)) KB"
