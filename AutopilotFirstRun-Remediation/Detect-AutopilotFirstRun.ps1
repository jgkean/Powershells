#Requires -Version 5.1
$ErrorActionPreference = 'SilentlyContinue'

function Test-InstallerBusy {
    $names = @('msiexec', 'AgentExecutor', 'TwingateWindowsInstaller')
    return [bool](Get-Process -Name $names -ErrorAction SilentlyContinue)
}

function Test-DesktopRuntime {
    param([int]$Major, [version]$Minimum)
    $root = Join-Path $env:ProgramFiles 'dotnet\shared\Microsoft.WindowsDesktop.App'
    if (-not (Test-Path -LiteralPath $root)) { return $false }
    $hit = Get-ChildItem -LiteralPath $root -Directory | ForEach-Object {
        try { [version]$_.Name } catch { $null }
    } | Where-Object { $_ -and $_.Major -eq $Major -and $_ -ge $Minimum } | Select-Object -First 1
    return [bool]$hit
}

function Test-TwingateReady {
    $binary = @(
        "$env:ProgramFiles\Twingate\Twingate.exe",
        "$env:ProgramFiles\Twingate\Twingate.Service.exe"
    ) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    $service = Get-Service -Name 'Twingate.Service' -ErrorAction SilentlyContinue
    if (-not $binary -and -not $service) { return $false }
    $hive = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
    $hit = Get-ChildItem -LiteralPath $hive | ForEach-Object { Get-ItemProperty $_.PSPath } | Where-Object {
        $_.DisplayName -match '^Twingate(\s|$)' -and $_.DisplayName -notmatch 'TAP' -and $_.Publisher -match 'Twingate' -and $_.DisplayVersion
    } | Select-Object -First 1
    return [bool]$hit
}

function Test-EgnyteReady {
    $service = @('EgnyteConnectDesktopUpdate64bit', 'EgnyteDrive', 'EgnyteSyncService') | Where-Object {
        Get-Service -Name $_ -ErrorAction SilentlyContinue
    } | Select-Object -First 1
    $binary = @(
        "$env:ProgramFiles\Egnyte Connect\EgnyteClient.exe",
        "$env:ProgramFiles\Egnyte\EgnyteClient.exe"
    ) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
    if (-not $service -or -not $binary) { return $false }
    $hive = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
    $hit = Get-ChildItem -LiteralPath $hive | ForEach-Object { Get-ItemProperty $_.PSPath } | Where-Object {
        $_.DisplayName -like 'Egnyte Desktop App*' -and $_.Publisher -match 'Egnyte' -and $_.DisplayVersion
    } | ForEach-Object {
        try { [version](($_.DisplayVersion -replace '[^\d\.]', '') -replace '\.+', '.').Trim('.') } catch { $null }
    } | Where-Object { $_ -and $_ -ge [version]'4.6.0.203' } | Select-Object -First 1
    return [bool]$hit
}

if (Test-InstallerBusy) {
    Write-Output 'BUSY'
    exit 0
}
$stamp = 'HKLM:\SOFTWARE\MonteRosa\AutopilotBootstrap'
$attempts = 0
if (Test-Path -LiteralPath $stamp) {
    $attempts = [int](Get-ItemProperty -LiteralPath $stamp -Name RemediationAttempts -ErrorAction SilentlyContinue).RemediationAttempts
}
if ($attempts -ge 6) {
    Write-Output 'ATTEMPT_LIMIT'
    exit 0
}
$ready = (Test-DesktopRuntime -Major 8 -Minimum ([version]'8.0.19')) -and
    (Test-DesktopRuntime -Major 6 -Minimum ([version]'6.0.32')) -and
    (Test-TwingateReady) -and
    (Test-EgnyteReady)
if ($ready) {
    Write-Output 'COMPLIANT'
    exit 0
}
exit 1
