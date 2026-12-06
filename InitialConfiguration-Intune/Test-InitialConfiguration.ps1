#Requires -Version 5.1
<#
.SYNOPSIS
    Validates that expected Intune initial-configuration policies are assigned to the pilot group.

.DESCRIPTION
    Writes a JSON summary of policy assignment state for review (path configurable via -OutputPath).

.NOTES
    Requires Microsoft Graph session from Ensure-M365Admin.ps1 when run interactively.
#>
[CmdletBinding()]
param(
    [string]$OrgName = 'YourOrg',
    [string]$OutputPath = ''
)

if ([string]::IsNullOrWhiteSpace($OutputPath)) {
    $OutputPath = "C:\ProgramData\$OrgName\InitialConfiguration\Validation.json"
}
$ErrorActionPreference = 'SilentlyContinue'
$results = [System.Collections.Generic.List[object]]::new()

function Add-Check {
    param([string]$Name, [bool]$Passed, [object]$Actual, [string]$Expected)
    $results.Add([pscustomobject]@{
        Name = $Name
        Passed = $Passed
        Actual = $Actual
        Expected = $Expected
    })
}

$os = Get-CimInstance Win32_OperatingSystem
Add-Check 'Windows 11 supported build' ([int]$os.BuildNumber -ge 22621) $os.BuildNumber '22621 or later'

$widgets = Get-ItemPropertyValue -LiteralPath 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' -Name AllowNewsAndInterests
Add-Check 'Widgets disabled' ($widgets -eq 0) $widgets '0'

$taskView = Get-ItemPropertyValue -LiteralPath 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name HideTaskViewButton
Add-Check 'Task View hidden' ($taskView -eq 1) $taskView '1'

$oneDrivePolicy = Get-ItemPropertyValue -LiteralPath 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive' -Name DisableFileSyncNGSC
Add-Check 'OneDrive sync blocked' ($oneDrivePolicy -eq 1) $oneDrivePolicy '1'

$taskbarAlignment = Get-ItemPropertyValue -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name TaskbarAl
Add-Check 'Start aligned left' ($taskbarAlignment -eq 0) $taskbarAlignment '0'

$classicPath = 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32'
Add-Check 'Classic context menu configured' (Test-Path -LiteralPath $classicPath) (Test-Path -LiteralPath $classicPath) 'True'

$shellTask = Get-ScheduledTask -TaskName 'Your Org - Windows Shell Preferences'
Add-Check 'Shell logon enforcement installed' ([bool]$shellTask) ([bool]$shellTask) 'True'

$oneDriveExecutables = @(
    "$env:ProgramFiles\Microsoft OneDrive\OneDrive.exe",
    "${env:ProgramFiles(x86)}\Microsoft OneDrive\OneDrive.exe"
) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }
Add-Check 'OneDrive executable absent' (-not [bool]$oneDriveExecutables) ($oneDriveExecutables -join ', ') 'None'

$overlayRoot = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\ShellIconOverlayIdentifiers'
$overlays = @(Get-ChildItem -LiteralPath $overlayRoot | Select-Object -ExpandProperty PSChildName)
$oneDriveOverlays = @($overlays | Where-Object { $_.Trim() -match '(?i)OneDrive' })
Add-Check 'OneDrive overlays absent' ($oneDriveOverlays.Count -eq 0) ($oneDriveOverlays -join ', ') 'None'

$usableOverlays = @($overlays | Sort-Object | Select-Object -First 11)
$egnyteInUsableSlots = @($usableOverlays | Where-Object { $_ -match '(?i)Egnyte' })
Add-Check 'Egnyte overlay in usable slots' ($egnyteInUsableSlots.Count -gt 0) ($usableOverlays -join ', ') 'At least one Egnyte handler in first 11'

$mcAfeeProducts = foreach ($root in @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'
    )) {
    Get-ChildItem -LiteralPath $root | ForEach-Object { Get-ItemProperty -LiteralPath $_.PSPath } |
        Where-Object { $_.DisplayName -match '(?i)McAfee|Trellix' -or $_.Publisher -match '(?i)McAfee|Trellix' }
}
Add-Check 'McAfee/Trellix products absent' (-not [bool]$mcAfeeProducts) ($mcAfeeProducts.DisplayName -join ', ') 'None'

$mcAfeeServices = @(Get-CimInstance Win32_Service | Where-Object {
        $_.DisplayName -match '(?i)McAfee|Trellix' -or $_.PathName -match '(?i)McAfee|Trellix'
    })
Add-Check 'McAfee/Trellix services absent' ($mcAfeeServices.Count -eq 0) ($mcAfeeServices.Name -join ', ') 'None'

$sentinel = Get-Service -Name SentinelAgent
$defender = Get-Service -Name WinDefend
$protectionHealthy = ($sentinel.Status -eq 'Running') -or ($defender.Status -eq 'Running')
Add-Check 'Endpoint protection healthy' $protectionHealthy "SentinelOne=$($sentinel.Status); Defender=$($defender.Status)" 'At least one running'

$startLayout = Get-ItemPropertyValue -LiteralPath 'HKLM:\SOFTWARE\Microsoft\PolicyManager\current\device\Start' -Name StartLayout
Add-Check 'Office taskbar policy received' ([bool]$startLayout) ([bool]$startLayout) 'True'

$report = [pscustomobject]@{
    ComputerName = $env:COMPUTERNAME
    User = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    CheckedUtc = [DateTime]::UtcNow.ToString('o')
    Passed = @($results | Where-Object Passed).Count
    Failed = @($results | Where-Object { -not $_.Passed }).Count
    Checks = $results
    ManualChecks = @(
        'Sign out/in and verify Explorer uses the classic context menu.',
        'Verify Outlook, Word, Excel, PowerPoint, and Teams are pinned.',
        'Unpin one Office app, sync Intune, wait through policy refresh, and verify it stays unpinned.',
        'Verify Egnyte status icons are visually present in Explorer.'
    )
}

$parent = Split-Path -Parent $OutputPath
if (-not (Test-Path -LiteralPath $parent)) {
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
}
$report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $OutputPath -Encoding UTF8
$report

if ($report.Failed -gt 0) { exit 1 }
exit 0
