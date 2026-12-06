#Requires -RunAsAdministrator
#Requires -Version 5.1
<#
.SYNOPSIS
    ITDESK-PC test helper for 7-Zip Intune deploy (fresh install + upgrade).

.PARAMETER Phase
    PrepFresh   - Remove 7-Zip completely; verify Intune should install.
    VerifyFresh - After sync: confirm 26.1.0 on disk and detection passes.
    PrepDowngrade - Install an older 7-Zip; verify Intune should upgrade.
    VerifyUpgrade - After sync: confirm 26.1.0 restored.
    Status      - Quick state only (default).

.EXAMPLE
    .\Test-7zipIntuneCycle.ps1 -Phase PrepFresh
    cd C:\Users\Admin-JonKean\Desktop\IntuneDeploy
    .\Force-IntuneAppRefresh.ps1 -OmadmOnly -AppNameFilter '7-Zip' -WatchMinutes 15
    .\Test-7zipIntuneCycle.ps1 -Phase VerifyFresh
#>
[CmdletBinding()]
param(
    [ValidateSet('Status', 'PrepFresh', 'VerifyFresh', 'PrepDowngrade', 'VerifyUpgrade')]
    [string]$Phase = 'Status',
    [string]$TargetVersion = '26.1.0',
    [string]$DowngradeVersion = '24.9.0'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$DetectScript = Join-Path $PSScriptRoot 'Detect-7zip.ps1'
$SevenZipExe  = Join-Path ${env:ProgramFiles} '7-Zip\7z.exe'
$ChocoExe     = Join-Path $env:ProgramData 'chocolatey\bin\choco.exe'

function Get-SevenZipState {
    $fileVer = $null
    if (Test-Path -LiteralPath $SevenZipExe) {
        $fileVer = (Get-Item -LiteralPath $SevenZipExe).VersionInfo.ProductVersion
    }

    $chocoLines = @()
    if (Test-Path -LiteralPath $ChocoExe) {
        foreach ($id in @('7zip.install', '7zip')) {
            $line = & $ChocoExe list $id --exact --limit-output --no-color 2>$null | Select-Object -First 1
            if ($line) { $chocoLines += $line }
        }
    }

    $detectOut = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $DetectScript 2>$null
    $detectExit = $LASTEXITCODE

    [PSCustomObject]@{
        SevenZipExe   = $SevenZipExe
        FilePresent   = Test-Path -LiteralPath $SevenZipExe
        FileVersion   = $fileVer
        ChocoPackages = ($chocoLines -join '; ')
        DetectOutput  = ($detectOut | Out-String).Trim()
        DetectExit    = $detectExit
        ShouldInstall = [string]::IsNullOrWhiteSpace(($detectOut | Out-String).Trim())
    }
}

function Write-State {
    param($State)
    Write-Host "`n=== 7-Zip state ===" -ForegroundColor Cyan
    Write-Host "  7z.exe present : $($State.FilePresent)"
    Write-Host "  File version   : $($State.FileVersion)"
    Write-Host "  Choco packages : $($State.ChocoPackages)"
    Write-Host "  Detect output  : $(if ($State.DetectOutput) { $State.DetectOutput } else { '(none)' })"
    Write-Host "  Detect exit    : $($State.DetectExit)"
    Write-Host "  Intune action  : $(if ($State.ShouldInstall) { 'SHOULD INSTALL' } else { 'already compliant' })" -ForegroundColor $(if ($State.ShouldInstall) { 'Yellow' } else { 'Green' })
}

function Remove-SevenZipCompletely {
    if (-not (Test-Path -LiteralPath $ChocoExe)) {
        Write-Host 'Chocolatey not found; removing Program Files copy only.' -ForegroundColor Yellow
    }
    else {
        foreach ($id in @('7zip', '7zip.install')) {
            Write-Host "  choco uninstall $id ..."
            & $ChocoExe uninstall $id -y --exact --no-progress --force
        }
    }

    $paths = @(
        (Join-Path ${env:ProgramFiles} '7-Zip')
        (Join-Path ${env:ProgramFiles(x86)} '7-Zip')
    )
    foreach ($p in $paths) {
        if (Test-Path -LiteralPath $p) {
            Write-Host "  Removing $p ..."
            Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Install-OlderSevenZip {
    param([string]$Version)

    if (-not (Test-Path -LiteralPath $ChocoExe)) {
        throw 'Chocolatey required for downgrade test. Deploy Chocolatey app first.'
    }

    Remove-SevenZipCompletely
    Write-Host "  Installing 7zip.install $Version via choco ..."
    & $ChocoExe install 7zip.install --version=$Version -y --exact --no-progress --force
    if ($LASTEXITCODE -notin 0, 1641, 3010) {
        throw "choco install failed with exit $LASTEXITCODE"
    }
}

switch ($Phase) {
    'Status' {
        Write-State (Get-SevenZipState)
    }
    'PrepFresh' {
        Write-Host 'Removing all 7-Zip traces for fresh-install test...' -ForegroundColor Cyan
        Remove-SevenZipCompletely
        Write-State (Get-SevenZipState)
        Write-Host "`nNext (elevated):" -ForegroundColor Green
        Write-Host @"

cd C:\Users\Admin-JonKean\Desktop\IntuneDeploy
.\Force-IntuneAppRefresh.ps1 -OmadmOnly -AppNameFilter '7-Zip' -WatchMinutes 15
.\7zip-Intune-v1\Test-7zipIntuneCycle.ps1 -Phase VerifyFresh

"@
    }
    'VerifyFresh' {
        $state = Get-SevenZipState
        Write-State $state
        if (-not $state.FilePresent) { throw 'FAIL: 7z.exe still missing after Intune sync.' }
        if ($state.ShouldInstall) { throw 'FAIL: Detection still says not installed / Intune has not finished.' }
        if ($state.FileVersion -notlike "$($TargetVersion -replace '[^\d\.]','')*") {
            throw "FAIL: Expected version ~$TargetVersion, got $($state.FileVersion)"
        }
        Write-Host "`nPASS: Fresh install test — 7-Zip $TargetVersion present and detected." -ForegroundColor Green
    }
    'PrepDowngrade' {
        Write-Host "Installing older 7-Zip ($DowngradeVersion) for upgrade test..." -ForegroundColor Cyan
        Install-OlderSevenZip -Version $DowngradeVersion
        Write-State (Get-SevenZipState)
        Write-Host "`nNext (elevated):" -ForegroundColor Green
        Write-Host @"

cd C:\Users\Admin-JonKean\Desktop\IntuneDeploy
.\Force-IntuneAppRefresh.ps1 -OmadmOnly -AppNameFilter '7-Zip' -WatchMinutes 15
.\7zip-Intune-v1\Test-7zipIntuneCycle.ps1 -Phase VerifyUpgrade

"@
    }
    'VerifyUpgrade' {
        $state = Get-SevenZipState
        Write-State $state
        if (-not $state.FilePresent) { throw 'FAIL: 7z.exe missing after upgrade sync.' }
        if ($state.ShouldInstall) { throw 'FAIL: Detection failed — upgrade not applied yet.' }
        if ($state.FileVersion -notlike "$($TargetVersion -replace '[^\d\.]','')*") {
            throw "FAIL: Expected $TargetVersion after upgrade, got $($state.FileVersion)"
        }
        Write-Host "`nPASS: Upgrade test — Intune restored 7-Zip $TargetVersion." -ForegroundColor Green
    }
}
