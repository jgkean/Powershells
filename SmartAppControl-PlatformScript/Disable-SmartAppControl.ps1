#Requires -Version 5.1
<#
.SYNOPSIS
    Turns off Windows 11 Smart App Control.

.DESCRIPTION
    Smart App Control state lives in
    HKLM\SYSTEM\CurrentControlSet\Control\CI\Policy -> VerifiedAndReputablePolicyState
        0 = Off
        1 = On (enforcement)
        2 = Evaluation

    Setting the value to 0 and rebooting turns the feature off. Windows treats
    "Off" as terminal: it cannot be turned back on without reinstalling or
    resetting Windows.

.PARAMETER Mode
    Disable  Set the policy state to Off (default).
    Detect   Report state only. Exit 0 = already Off, exit 1 = still On/Evaluation.

.EXAMPLE
    .\Disable-SmartAppControl.ps1
    .\Disable-SmartAppControl.ps1 -Mode Detect
#>
[CmdletBinding()]
param(
    [ValidateSet('Disable', 'Detect')]
    [string]$Mode = 'Disable'
)


$OrgName = 'YourOrg'
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:Version = '1.0.0'
$script:PolicyKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy'
$script:PolicyName = 'VerifiedAndReputablePolicyState'
$script:LogPath = "C:\ProgramData\$OrgName\Logs\SmartAppControl.log"

function Write-Log {
    param([string]$Message, [ValidateSet('INFO', 'WARN', 'ERROR')][string]$Level = 'INFO')
    $line = '{0:yyyy-MM-dd HH:mm:ss} [{1}] {2}' -f (Get-Date), $Level, $Message
    Write-Output $line
    try {
        $parent = Split-Path -Parent $script:LogPath
        if (-not (Test-Path -LiteralPath $parent)) {
            New-Item -ItemType Directory -Path $parent -Force | Out-Null
        }
        Add-Content -LiteralPath $script:LogPath -Value $line -Encoding UTF8
    }
    catch { }
}

function Get-SmartAppControlState {
    if (-not (Test-Path -LiteralPath $script:PolicyKey)) {
        return $null
    }
    $item = Get-ItemProperty -LiteralPath $script:PolicyKey -Name $script:PolicyName -ErrorAction SilentlyContinue
    if ($null -eq $item) {
        return $null
    }
    return [int]$item.($script:PolicyName)
}

function Format-State {
    param($State)
    if ($null -eq $State) {
        return 'Not present (feature unavailable on this build/install)'
    }
    switch ($State) {
        0 { 'Off' }
        1 { 'On (enforcement)' }
        2 { 'Evaluation' }
        default { "Unknown ($State)" }
    }
}

function Test-Elevated {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    return ([Security.Principal.WindowsPrincipal]$identity).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

Write-Log "Disable-SmartAppControl v$script:Version starting in mode '$Mode'."

$current = Get-SmartAppControlState
Write-Log "Current Smart App Control state: $(Format-State $current)"

if ($Mode -eq 'Detect') {
    if ($current -eq 0 -or $null -eq $current) {
        Write-Log 'Detection result: compliant (Smart App Control is not active).'
        exit 0
    }
    Write-Log 'Detection result: non-compliant (Smart App Control is still active).' -Level 'WARN'
    exit 1
}

if (-not (Test-Elevated)) {
    Write-Log 'This script must run elevated (admin or SYSTEM).' -Level 'ERROR'
    exit 1
}

if ($current -eq 0) {
    Write-Log 'Smart App Control is already Off. Nothing to do.'
    exit 0
}

if ($null -eq $current) {
    Write-Log 'Policy value is absent; writing 0 so the feature stays off if it is ever evaluated.'
}

try {
    if (-not (Test-Path -LiteralPath $script:PolicyKey)) {
        New-Item -Path $script:PolicyKey -Force | Out-Null
    }
    New-ItemProperty -LiteralPath $script:PolicyKey -Name $script:PolicyName `
        -Value 0 -PropertyType DWord -Force | Out-Null
}
catch {
    Write-Log "Failed to write $script:PolicyName : $($_.Exception.Message)" -Level 'ERROR'
    exit 1
}

$new = Get-SmartAppControlState
if ($new -ne 0) {
    Write-Log "Write did not stick. State is still $(Format-State $new)." -Level 'ERROR'
    exit 1
}

Write-Log 'Smart App Control set to Off. A reboot is required for the change to take effect.'
exit 0
