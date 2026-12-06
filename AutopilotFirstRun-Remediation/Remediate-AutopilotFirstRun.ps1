#Requires -Version 5.1
<#
.SYNOPSIS
    Intune remediation script paired with Detect-AutopilotFirstRun.ps1.

.DESCRIPTION
    Increments a local remediation attempt counter, logs actions, restarts the Intune
    Management Extension after clearing Win32 app GRS retry-block registry keys, and
    re-triggers Microsoft MDM enrollment via deviceenroller.exe so Win32 app installs
    can retry during Autopilot first run.

.NOTES
    Deploy with Detect-AutopilotFirstRun.ps1 as an Intune Proactive Remediation
    (Settings > Endpoint security > Remediations). Run in 64-bit PowerShell as SYSTEM.

    Set $OrgName at the top of this script and in the detection script to the same
    value. The attempt counter is stored at
    HKLM:\SOFTWARE\<OrgName>\AutopilotBootstrap (RemediationAttempts, DWORD).
    Logs append to C:\ProgramData\<OrgName>\AutopilotBootstrap\Remediation.log.

    Exit code and pipeline output:
      Exit 0, output RETRY_REQUESTED attempt=<n> - Remediation ran; n is the new attempt count.
#>
$ErrorActionPreference = 'Continue'

$OrgName = 'YourOrg'

$stamp = "HKLM:\SOFTWARE\$OrgName\AutopilotBootstrap"
$log = Join-Path $env:ProgramData "$OrgName\AutopilotBootstrap\Remediation.log"
New-Item -ItemType Directory -Path (Split-Path $log) -Force | Out-Null
New-Item -Path $stamp -Force | Out-Null
$attempts = [int](Get-ItemProperty -LiteralPath $stamp -Name RemediationAttempts -ErrorAction SilentlyContinue).RemediationAttempts
$attempts++
New-ItemProperty -Path $stamp -Name RemediationAttempts -Value $attempts -PropertyType DWord -Force | Out-Null
function Write-Log([string]$Message) {
    Add-Content -LiteralPath $log -Value ("{0:yyyy-MM-dd HH:mm:ss} {1}" -f (Get-Date), $Message) -Encoding UTF8
}
Write-Log "Remediation attempt $attempts"

$svc = 'IntuneManagementExtension'
Stop-Service -Name $svc -Force -ErrorAction SilentlyContinue
Get-Process -Name 'AgentExecutor' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Seconds 2
$root = 'HKLM:\SOFTWARE\Microsoft\IntuneManagementExtension\Win32Apps'
$removed = 0
if (Test-Path $root) {
    $grs = @(Get-ChildItem $root -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -eq 'GRS' })
    foreach ($key in $grs) {
        Remove-Item -LiteralPath $key.PSPath -Recurse -Force -ErrorAction SilentlyContinue
        if (-not (Test-Path -LiteralPath $key.PSPath)) { $removed++ }
    }
}
Write-Log "Removed $removed retry-block keys"
Start-Service -Name $svc -ErrorAction SilentlyContinue

$enrollmentRoot = 'HKLM:\SOFTWARE\Microsoft\Enrollments'
foreach ($entry in @(Get-ChildItem $enrollmentRoot -ErrorAction SilentlyContinue)) {
    $props = Get-ItemProperty -Path $entry.PSPath -ErrorAction SilentlyContinue
    $provider = [string]$props.ProviderID
    $url = [string]$props.DiscoveryServiceFullURL
    if ($provider -ne 'MS DM Server' -and $url -notmatch 'manage\.microsoft\.com') { continue }
    $exe = Join-Path $env:WINDIR 'System32\deviceenroller.exe'
    if (Test-Path $exe) {
        Start-Process -FilePath $exe -ArgumentList @('/o', $entry.PSChildName, '/c', '/b') -WindowStyle Hidden | Out-Null
        Write-Log "Started deviceenroller for $($entry.PSChildName)"
    }
}
Write-Output "RETRY_REQUESTED attempt=$attempts"
exit 0