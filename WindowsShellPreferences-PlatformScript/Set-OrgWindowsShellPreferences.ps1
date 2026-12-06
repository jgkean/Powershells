#Requires -Version 5.1
<#
.SYNOPSIS
    Installs per-user Windows shell preferences (taskbar, classic context menu) via logon scheduled task.

.DESCRIPTION
    Modes: Install (SYSTEM), User (current user), Validate, Remove. State under ProgramData and HKLM.

.NOTES
    Set `$OrgName` before deployment. Log: C:\ProgramData\<OrgName>\Logs\WindowsShellPreferences.log
#>
[CmdletBinding()]
param(
    [ValidateSet('Install', 'User', 'Validate', 'Remove')]
    [string]$Mode = 'Install'
)


$OrgName = 'YourOrg'
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:Version = '1.0.0'
$script:StateRoot = "C:\ProgramData\$OrgName\WindowsShellPreferences"
$script:InstalledScript = Join-Path $script:StateRoot 'Set-OrgWindowsShellPreferences.ps1'
$script:LogPath = "C:\ProgramData\$OrgName\Logs\WindowsShellPreferences.log"
$script:TaskName = 'Your Org - Windows Shell Preferences'
$script:ClassicMenuClsid = '{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}'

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

function Set-RegistryValue {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Name,
        [Parameter(Mandatory)][AllowEmptyString()][object]$Value,
        [ValidateSet('String', 'DWord')][string]$Type = 'DWord'
    )
    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -Path $Path -Force | Out-Null
    }
    if ($Name -eq '') {
        Set-Item -LiteralPath $Path -Value $Value -Force
    }
    else {
        New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
    }
}

function Set-ShellPreferences {
    param([Parameter(Mandatory)][string]$HiveRoot)

    $advanced = Join-Path $HiveRoot 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    Set-RegistryValue -Path $advanced -Name 'TaskbarAl' -Value 0

    $classicMenu = Join-Path $HiveRoot "Software\Classes\CLSID\$($script:ClassicMenuClsid)\InprocServer32"
    Set-RegistryValue -Path $classicMenu -Name '' -Value '' -Type String
}

function Remove-ShellPreferences {
    param([Parameter(Mandatory)][string]$HiveRoot)

    $advanced = Join-Path $HiveRoot 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    if (Test-Path -LiteralPath $advanced) {
        Remove-ItemProperty -LiteralPath $advanced -Name 'TaskbarAl' -Force -ErrorAction SilentlyContinue
    }

    $classicMenu = Join-Path $HiveRoot "Software\Classes\CLSID\$($script:ClassicMenuClsid)"
    Remove-Item -LiteralPath $classicMenu -Recurse -Force -ErrorAction SilentlyContinue
}

function Invoke-OfflineHive {
    param(
        [Parameter(Mandatory)][string]$NtUserDat,
        [Parameter(Mandatory)][scriptblock]$Action
    )

    $mountName = 'MRXShell_{0}' -f ([guid]::NewGuid().ToString('N'))
    $mountPath = "Registry::HKEY_USERS\$mountName"
    try {
        $output = & reg.exe load "HKU\$mountName" $NtUserDat 2>&1
        if ($LASTEXITCODE -ne 0) {
            throw "reg load failed for '$NtUserDat': $output"
        }
        & $Action $mountPath
    }
    finally {
        [gc]::Collect()
        [gc]::WaitForPendingFinalizers()
        & reg.exe unload "HKU\$mountName" 2>&1 | Out-Null
    }
}

function Get-ProfileRecords {
    $profileList = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList'
    foreach ($key in @(Get-ChildItem -LiteralPath $profileList -ErrorAction SilentlyContinue)) {
        $profilePath = [Environment]::ExpandEnvironmentVariables(
            [string](Get-ItemPropertyValue -LiteralPath $key.PSPath -Name ProfileImagePath -ErrorAction SilentlyContinue)
        )
        if (-not $profilePath -or $profilePath -match '\\(Default|Public|defaultuser0)$') { continue }
        $ntUser = Join-Path $profilePath 'NTUSER.DAT'
        if (-not (Test-Path -LiteralPath $ntUser -PathType Leaf)) { continue }
        [pscustomobject]@{
            Sid = $key.PSChildName
            ProfilePath = $profilePath
            NtUserDat = $ntUser
        }
    }
}

function Invoke-ForAllProfiles {
    param([Parameter(Mandatory)][scriptblock]$Action)

    foreach ($profile in @(Get-ProfileRecords)) {
        $loadedRoot = "Registry::HKEY_USERS\$($profile.Sid)"
        try {
            if (Test-Path -LiteralPath $loadedRoot) {
                & $Action $loadedRoot
            }
            else {
                Invoke-OfflineHive -NtUserDat $profile.NtUserDat -Action $Action
            }
            Write-Log "Applied shell preferences to '$($profile.ProfilePath)'."
        }
        catch {
            Write-Log "Could not process '$($profile.ProfilePath)': $($_.Exception.Message)" -Level WARN
        }
    }

    $defaultNtUser = 'C:\Users\Default\NTUSER.DAT'
    if (Test-Path -LiteralPath $defaultNtUser) {
        Invoke-OfflineHive -NtUserDat $defaultNtUser -Action $Action
        Write-Log 'Applied shell preferences to the Default profile.'
    }
}

function Install-UserLogonTask {
    if (-not (Test-Path -LiteralPath $script:StateRoot)) {
        New-Item -ItemType Directory -Path $script:StateRoot -Force | Out-Null
    }
    $source = [IO.Path]::GetFullPath($PSCommandPath)
    $destination = [IO.Path]::GetFullPath($script:InstalledScript)
    if (-not $source.Equals($destination, [StringComparison]::OrdinalIgnoreCase)) {
        Copy-Item -LiteralPath $source -Destination $destination -Force
    }

    $arguments = "-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$script:InstalledScript`" -Mode User"
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $arguments
    $trigger = New-ScheduledTaskTrigger -AtLogOn
    $principal = New-ScheduledTaskPrincipal -GroupId 'S-1-5-32-545' -RunLevel Limited
    $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Minutes 5) -StartWhenAvailable
    Register-ScheduledTask -TaskName $script:TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
}

function Test-CurrentUserCompliance {
    $taskbar = Get-ItemPropertyValue -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' -Name TaskbarAl -ErrorAction SilentlyContinue
    $classic = "HKCU:\Software\Classes\CLSID\$($script:ClassicMenuClsid)\InprocServer32"
    return ($taskbar -eq 0 -and (Test-Path -LiteralPath $classic))
}

switch ($Mode) {
    'Install' {
        Install-UserLogonTask
        Invoke-ForAllProfiles -Action { param($root) Set-ShellPreferences -HiveRoot $root }
        New-Item -Path "HKLM:\SOFTWARE\$OrgName\WindowsShellPreferences" -Force | Out-Null
        New-ItemProperty -Path "HKLM:\SOFTWARE\$OrgName\WindowsShellPreferences" -Name Version -Value $script:Version -PropertyType String -Force | Out-Null
        New-ItemProperty -Path "HKLM:\SOFTWARE\$OrgName\WindowsShellPreferences" -Name LastRunUtc -Value ([DateTime]::UtcNow.ToString('o')) -PropertyType String -Force | Out-Null
        Write-Log 'Shell preferences installed. They apply to each user at logon.'
    }
    'User' {
        Set-ShellPreferences -HiveRoot 'HKCU:'
        Write-Log "Shell preferences applied for '$env:USERNAME'."
    }
    'Validate' {
        if ((Get-ScheduledTask -TaskName $script:TaskName -ErrorAction SilentlyContinue) -and
            (Test-Path -LiteralPath $script:InstalledScript) -and
            (Test-CurrentUserCompliance)) {
            Write-Output 'COMPLIANT: shell preferences and logon enforcement are present.'
            exit 0
        }
        Write-Error 'NONCOMPLIANT: shell preferences or logon enforcement are missing.'
        exit 1
    }
    'Remove' {
        Unregister-ScheduledTask -TaskName $script:TaskName -Confirm:$false -ErrorAction SilentlyContinue
        Invoke-ForAllProfiles -Action { param($root) Remove-ShellPreferences -HiveRoot $root }
        Remove-Item -LiteralPath $script:StateRoot -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath "HKLM:\SOFTWARE\$OrgName\WindowsShellPreferences" -Recurse -Force -ErrorAction SilentlyContinue
        Write-Log 'Shell preference enforcement removed.'
    }
}
