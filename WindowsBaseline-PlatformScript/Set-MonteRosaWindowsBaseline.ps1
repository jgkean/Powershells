#Requires -Version 5.1
<#
.SYNOPSIS
    Applies the Monte Rosa Windows 11 workstation baseline.

.DESCRIPTION
    Idempotent Windows 11 cleanup and configuration script designed for either:
      - an elevated Shift+F10 PowerShell session during OOBE, or
      - an Intune platform script running as 64-bit SYSTEM.

    The script removes business-unnecessary inbox applications, safely disables
    and uninstalls OneDrive, restores local known-folder paths, configures the
    Windows shell, and applies the approved power settings.

    OneDrive removal is blocked if an existing user has a nonempty redirected
    known folder. Use -MigrateKnownFolders only after reviewing an Audit report.
    Files marked cloud-only are never copied automatically. Hydrated OneDrive
    files can retain a bare ReparsePoint attribute, so that flag alone is not
    treated as proof that content is unavailable locally.

    The OOBE network bypass is opt-in. It is suppressed whenever local evidence
    of Autopilot, Entra/domain join, or MDM enrollment is present.

.EXAMPLE
    .\Set-MonteRosaWindowsBaseline.ps1 -Mode Audit

.EXAMPLE
    .\Set-MonteRosaWindowsBaseline.ps1 -Mode Apply

.EXAMPLE
    .\Set-MonteRosaWindowsBaseline.ps1 -Mode Apply -EnableOobeNetworkBypass

.EXAMPLE
    .\Set-MonteRosaWindowsBaseline.ps1 -Mode Validate

.NOTES
    Log:    C:\ProgramData\MonteRosa\Logs\WindowsBaseline.log
    State:  HKLM:\SOFTWARE\MonteRosa\WindowsBaseline
    Script: C:\ProgramData\MonteRosa\WindowsBaseline\Set-MonteRosaWindowsBaseline.ps1
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [ValidateSet('Audit', 'Apply', 'User', 'Validate')]
    [string]$Mode = 'Apply',

    [switch]$MigrateKnownFolders,

    [switch]$EnableOobeNetworkBypass,

    [switch]$NoRestart
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:Version = '1.0.0'
$script:SourceScriptPath = $PSCommandPath
$script:StateRoot = 'C:\ProgramData\MonteRosa\WindowsBaseline'
$script:InstalledScript = Join-Path $script:StateRoot 'Set-MonteRosaWindowsBaseline.ps1'
$script:MachineLog = 'C:\ProgramData\MonteRosa\Logs\WindowsBaseline.log'
$script:LogFile = $script:MachineLog
$script:RegistryRoot = 'HKLM:\SOFTWARE\MonteRosa\WindowsBaseline'
$script:TaskName = 'Monte Rosa - Windows Baseline User Settings'
$script:TaskPath = '\'
$script:ApplyChanges = -not [bool]$WhatIfPreference
$script:Findings = [System.Collections.Generic.List[object]]::new()
$script:CriticalFailure = $false

$script:RemoveAppPatterns = @(
    'Clipchamp.Clipchamp',
    'Microsoft.549981C3F5F10',
    'Microsoft.BingNews',
    'Microsoft.BingWeather',
    'Microsoft.GamingApp',
    'Microsoft.GetHelp',
    'Microsoft.Getstarted',
    'Microsoft.MicrosoftOfficeHub',
    'Microsoft.MicrosoftSolitaireCollection',
    'Microsoft.MixedReality.Portal',
    'Microsoft.OutlookForWindows',
    'Microsoft.People',
    'Microsoft.SkypeApp',
    'Microsoft.Windows.DevHome',
    'Microsoft.WindowsFeedbackHub',
    'Microsoft.WindowsMaps',
    'Microsoft.WindowsSoundRecorder',
    'Microsoft.XboxApp',
    'Microsoft.XboxGameOverlay',
    'Microsoft.XboxGamingOverlay',
    'Microsoft.XboxSpeechToTextOverlay',
    'Microsoft.Xbox.TCUI',
    'Microsoft.YourPhone',
    'Microsoft.ZuneMusic',
    'Microsoft.ZuneVideo',
    'MicrosoftCorporationII.MicrosoftFamily',
    'MicrosoftTeams',
    'Microsoft.Copilot'
)

function Initialize-Logging {
    if ($Mode -eq 'User') {
        try {
            $userLogRoot = Join-Path $env:LOCALAPPDATA 'MonteRosa\Logs'
            if (-not (Test-Path -LiteralPath $userLogRoot)) {
                New-Item -ItemType Directory -Path $userLogRoot -Force | Out-Null
            }
            $script:LogFile = Join-Path $userLogRoot 'WindowsBaseline-User.log'
            return
        }
        catch {
            $script:LogFile = $null
            return
        }
    }

    try {
        $logRoot = Split-Path -Parent $script:MachineLog
        if (-not (Test-Path -LiteralPath $logRoot)) {
            New-Item -ItemType Directory -Path $logRoot -Force | Out-Null
        }
    }
    catch {
        $script:LogFile = $null
    }
}

function Write-BaselineLog {
    param(
        [Parameter(Mandatory)]
        [string]$Message,

        [ValidateSet('INFO', 'WARN', 'ERROR')]
        [string]$Level = 'INFO'
    )

    $line = '{0:yyyy-MM-dd HH:mm:ss} [{1}] {2}' -f (Get-Date), $Level, $Message
    Write-Output $line
    if ($script:LogFile) {
        try {
            Add-Content -LiteralPath $script:LogFile -Value $line -Encoding UTF8 -ErrorAction SilentlyContinue
        }
        catch { }
    }
}

function Add-Finding {
    param(
        [Parameter(Mandatory)]
        [string]$Area,

        [Parameter(Mandatory)]
        [ValidateSet('Pass', 'Info', 'Warning', 'Blocked', 'Fail')]
        [string]$Status,

        [Parameter(Mandatory)]
        [string]$Message
    )

    $script:Findings.Add([pscustomobject]@{
            Time    = (Get-Date).ToString('o')
            Area    = $Area
            Status  = $Status
            Message = $Message
        })

    $level = if ($Status -in @('Blocked', 'Fail')) {
        'ERROR'
    }
    elseif ($Status -eq 'Warning') {
        'WARN'
    }
    else {
        'INFO'
    }
    Write-BaselineLog "[$Area][$Status] $Message" -Level $level
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Assert-SupportedEnvironment {
    if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
        throw 'Use the 64-bit PowerShell host. In Intune, set "Run script in 64-bit PowerShell host" to Yes.'
    }

    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
    if ([int]$os.BuildNumber -lt 22000) {
        throw "This baseline supports Windows 11 only. Detected build $($os.BuildNumber)."
    }
}

function Set-RegistryValue {
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Name,

        [Parameter(Mandatory)]
        [AllowNull()]
        [object]$Value,

        [ValidateSet('String', 'ExpandString', 'Binary', 'DWord', 'MultiString', 'QWord')]
        [string]$Type = 'DWord'
    )

    if (-not $script:ApplyChanges) {
        Write-BaselineLog "WhatIf: set registry '$Path' value '$Name' to '$Value'"
        return
    }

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

function Remove-RegistryValueSafe {
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$Name
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        return
    }

    $property = Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue
    if (-not $property) {
        return
    }

    if (-not $script:ApplyChanges) {
        Write-BaselineLog "WhatIf: remove registry '$Path' value '$Name'"
        return
    }

    Remove-ItemProperty -LiteralPath $Path -Name $Name -Force -ErrorAction SilentlyContinue
}

function Remove-RegistryKeySafe {
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        return
    }

    if (-not $script:ApplyChanges) {
        Write-BaselineLog "WhatIf: remove registry key '$Path'"
        return
    }

    Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue
}

function Get-ProfileRecords {
    $profileRoot = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList'
    if (-not (Test-Path -LiteralPath $profileRoot)) {
        return @()
    }

    $records = foreach ($key in Get-ChildItem -LiteralPath $profileRoot -ErrorAction SilentlyContinue) {
        $sid = $key.PSChildName
        if ($sid -notmatch '^S-1-5-21-(\d+-){3}\d+$') {
            continue
        }

        $properties = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction SilentlyContinue
        $profileProperty = if ($properties) {
            $properties.PSObject.Properties['ProfileImagePath']
        }
        else {
            $null
        }
        if (-not $profileProperty -or [string]::IsNullOrWhiteSpace([string]$profileProperty.Value)) {
            continue
        }

        $profilePath = [Environment]::ExpandEnvironmentVariables([string]$profileProperty.Value)
        if (-not (Test-Path -LiteralPath $profilePath)) {
            continue
        }

        [pscustomobject]@{
            Sid         = $sid
            ProfilePath = $profilePath
            NtUserDat   = Join-Path $profilePath 'NTUSER.DAT'
        }
    }

    return @($records)
}

function Mount-ProfileHive {
    param(
        [Parameter(Mandatory)]
        [string]$Sid,

        [Parameter(Mandatory)]
        [string]$NtUserDat
    )

    $loadedPath = "Registry::HKEY_USERS\$Sid"
    if (Test-Path -LiteralPath $loadedPath) {
        return [pscustomobject]@{
            Root            = $loadedPath
            MountName       = $null
            LoadedByScript  = $false
        }
    }

    if (-not (Test-Path -LiteralPath $NtUserDat)) {
        throw "NTUSER.DAT not found: $NtUserDat"
    }

    $mountName = 'MRBaseline_' + ($Sid -replace '[^A-Za-z0-9_]', '_')
    $nativePath = "HKU\$mountName"

    $output = & reg.exe load $nativePath $NtUserDat 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "Unable to load user hive '$NtUserDat': $($output -join ' ')"
    }

    return [pscustomobject]@{
        Root            = "Registry::HKEY_USERS\$mountName"
        MountName       = $mountName
        LoadedByScript  = $true
    }
}

function Dismount-ProfileHive {
    param([Parameter(Mandatory)][object]$Hive)

    if (-not $Hive.LoadedByScript) {
        return
    }

    [GC]::Collect()
    [GC]::WaitForPendingFinalizers()
    $output = & reg.exe unload "HKU\$($Hive.MountName)" 2>&1
    if ($LASTEXITCODE -ne 0) {
        Write-BaselineLog "Unable to unload hive '$($Hive.MountName)': $($output -join ' ')" -Level WARN
    }
}

function Get-DefaultProfileRecord {
    $defaultPath = 'C:\Users\Default'
    $ntUserDat = Join-Path $defaultPath 'NTUSER.DAT'
    if (-not (Test-Path -LiteralPath $ntUserDat)) {
        return $null
    }

    return [pscustomobject]@{
        Sid         = 'Default'
        ProfilePath = $defaultPath
        NtUserDat   = $ntUserDat
    }
}

function Get-RegistryPropertyValue {
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$Name
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        return $null
    }

    $item = Get-ItemProperty -LiteralPath $Path -ErrorAction SilentlyContinue
    if (-not $item) {
        return $null
    }

    $property = $item.PSObject.Properties[$Name]
    if (-not $property) {
        return $null
    }

    return $property.Value
}

function Expand-ProfileKnownFolderPath {
    param(
        [AllowNull()]
        [string]$Value,

        [Parameter(Mandatory)]
        [string]$ProfilePath
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return $null
    }

    $expanded = [regex]::Replace(
        $Value,
        '%USERPROFILE%',
        [System.Text.RegularExpressions.MatchEvaluator]{ param($match) $ProfilePath },
        [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
    )

    return [Environment]::ExpandEnvironmentVariables($expanded)
}

function Get-KnownFolderStates {
    param(
        [Parameter(Mandatory)]
        [string]$HiveRoot,

        [Parameter(Mandatory)]
        [string]$ProfilePath
    )

    $userShellPath = Join-Path $HiveRoot 'Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    $definitions = @(
        @{ Folder = 'Desktop';   Names = @('Desktop', '{B4BFCC3A-DB2C-424C-B029-7FE99A87C641}') },
        @{ Folder = 'Documents'; Names = @('Personal', '{F42EE2D3-909F-4907-887A-7DB247E9ABBD}') },
        @{ Folder = 'Pictures';  Names = @('My Pictures', '{0DDD015D-B06C-45D5-8C4C-F59713854639}') },
        @{ Folder = 'Downloads'; Names = @('{374DE290-123F-4565-9164-39C4925E467B}') },
        @{ Folder = 'Music';     Names = @('My Music', '{4BD8D571-6D19-48D3-BE97-422220080E43}') },
        @{ Folder = 'Videos';    Names = @('My Video', '{18989B1D-99B5-455B-841C-AB7C74E4DDFC}') },
        @{ Folder = 'Pictures\Camera Roll';    Names = @('{AB5FB87B-7CE2-4F83-915D-550546C45A48}') },
        @{ Folder = 'Pictures\Screenshots';    Names = @('{B7BEDE81-DF94-4682-A7D8-57A52620B86F}') },
        @{ Folder = 'Pictures\Saved Pictures'; Names = @('{E25B5812-BE88-4BD9-94B0-29233477B6C3}') }
    )

    foreach ($definition in $definitions) {
        $values = [System.Collections.Generic.List[object]]::new()
        foreach ($name in $definition.Names) {
            $rawValue = Get-RegistryPropertyValue -Path $userShellPath -Name $name
            if ([string]::IsNullOrWhiteSpace([string]$rawValue)) {
                continue
            }

            $expanded = Expand-ProfileKnownFolderPath -Value ([string]$rawValue) -ProfilePath $ProfilePath
            $isOneDriveValue =
                ([string]$rawValue -match '(?i)(^|[\\\/])OneDrive([\\\/]|$)') -or
                ($expanded -and $expanded.StartsWith((Join-Path $ProfilePath 'OneDrive'), [StringComparison]::OrdinalIgnoreCase))

            $values.Add([pscustomobject]@{
                    Name       = $name
                    RawValue   = [string]$rawValue
                    Expanded   = $expanded
                    IsOneDrive = $isOneDriveValue
                })
        }

        $oneDriveValue = @($values | Where-Object IsOneDrive | Select-Object -First 1)
        $preferredValue = if ($oneDriveValue.Count -gt 0) {
            $oneDriveValue[0]
        }
        elseif ($values.Count -gt 0) {
            $values[0]
        }
        else {
            $null
        }
        $localPath = Join-Path $ProfilePath $definition.Folder
        $distinctPaths = @($values | ForEach-Object { $_.Expanded } | Where-Object { $_ } | Sort-Object -Unique)

        [pscustomobject]@{
            FolderName   = $definition.Folder
            RegistryNames = @($definition.Names)
            RawValue     = if ($preferredValue) { $preferredValue.RawValue } else { $null }
            CurrentPath  = if ($preferredValue) { $preferredValue.Expanded } else { $null }
            LocalPath    = $localPath
            IsOneDrive   = $oneDriveValue.Count -gt 0
            HasConflictingValues = ($oneDriveValue.Count -gt 0 -and $distinctPaths.Count -gt 1)
        }
    }
}

function Test-DirectoryHasContent {
    param([AllowNull()][string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path -PathType Container)) {
        return $false
    }

    return $null -ne (Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue | Select-Object -First 1)
}

function Get-CloudPlaceholderCount {
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        return 0
    }

    $examined = 0
    foreach ($item in Get-ChildItem -LiteralPath $Path -Force -Recurse -ErrorAction SilentlyContinue) {
        $examined++
        if ($examined -gt 10000) {
            return -2
        }
        $attributeText = [string]$item.Attributes
        if ($attributeText -match 'Offline|RecallOnDataAccess|RecallOnOpen|Unpinned') {
            return 1
        }
    }
    return 0
}

function Get-MigrationCollisionCount {
    param(
        [Parameter(Mandatory)]
        [string]$Source,

        [Parameter(Mandatory)]
        [string]$Destination
    )

    if (-not (Test-Path -LiteralPath $Source -PathType Container)) {
        return 0
    }

    $count = 0
    foreach ($item in Get-ChildItem -LiteralPath $Source -Force -ErrorAction SilentlyContinue) {
        if (Test-Path -LiteralPath (Join-Path $Destination $item.Name)) {
            $count++
        }
    }
    return $count
}

function Copy-KnownFolderContentSafely {
    param(
        [Parameter(Mandatory)]
        [string]$Source,

        [Parameter(Mandatory)]
        [string]$Destination
    )

    if (-not (Test-DirectoryHasContent -Path $Source)) {
        return
    }

    $topLevelItems = @(Get-ChildItem -LiteralPath $Source -Force -ErrorAction Stop)
    foreach ($item in $topLevelItems) {
        $target = Join-Path $Destination $item.Name
        if (Test-Path -LiteralPath $target) {
            throw "Migration collision: '$target' already exists."
        }
    }

    if (-not $script:ApplyChanges) {
        Write-BaselineLog "WhatIf: copy known-folder content '$Source' -> '$Destination'"
        return
    }

    if (-not (Test-Path -LiteralPath $Destination)) {
        New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    }

    foreach ($item in $topLevelItems) {
        Copy-Item -LiteralPath $item.FullName -Destination $Destination -Recurse -Force -ErrorAction Stop
    }
}

function Set-LocalKnownFolderPath {
    param(
        [Parameter(Mandatory)]
        [string]$HiveRoot,

        [Parameter(Mandatory)]
        [string]$ProfilePath,

        [Parameter(Mandatory)]
        [string]$FolderName,

        [Parameter(Mandatory)]
        [string[]]$RegistryNames,

        [switch]$UserShellOnly
    )

    $userShellPath = Join-Path $HiveRoot 'Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    $shellPath = Join-Path $HiveRoot 'Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders'
    $expandValue = '%USERPROFILE%\' + $FolderName
    $absoluteValue = Join-Path $ProfilePath $FolderName
    foreach ($registryName in $RegistryNames) {
        Set-RegistryValue -Path $userShellPath -Name $registryName -Value $expandValue -Type ExpandString
        if (-not $UserShellOnly) {
            Set-RegistryValue -Path $shellPath -Name $registryName -Value $absoluteValue -Type String
        }
    }
}

function Remove-OneDriveUserReferences {
    param([Parameter(Mandatory)][string]$HiveRoot)

    $runPath = Join-Path $HiveRoot 'Software\Microsoft\Windows\CurrentVersion\Run'
    Remove-RegistryValueSafe -Path $runPath -Name 'OneDrive'
    Remove-RegistryValueSafe -Path $runPath -Name 'OneDriveSetup'

    $oneDriveClsid = '{018D5C66-4533-4307-9B53-224DE2ED1FE6}'
    Remove-RegistryKeySafe -Path (Join-Path $HiveRoot "Software\Classes\CLSID\$oneDriveClsid")
    Remove-RegistryKeySafe -Path (Join-Path $HiveRoot "Software\Classes\Wow6432Node\CLSID\$oneDriveClsid")
    Remove-RegistryKeySafe -Path (Join-Path $HiveRoot 'Software\Microsoft\OneDrive')
    Remove-RegistryKeySafe -Path (Join-Path $HiveRoot 'Software\SyncEngines\Providers\OneDrive')

    $namespaceRoot = Join-Path $HiveRoot 'Software\Microsoft\Windows\CurrentVersion\Explorer\Desktop\NameSpace'
    if (Test-Path -LiteralPath $namespaceRoot) {
        foreach ($namespaceKey in @(Get-ChildItem -LiteralPath $namespaceRoot -ErrorAction SilentlyContinue)) {
            $defaultValue = $null
            try {
                $defaultValue = (Get-Item -LiteralPath $namespaceKey.PSPath -ErrorAction Stop).GetValue('')
            }
            catch { }

            if ([string]$defaultValue -match '(?i)OneDrive') {
                Remove-RegistryKeySafe -Path $namespaceKey.PSPath
            }
        }
    }

    $syncRootManager = Join-Path $HiveRoot 'Software\Microsoft\Windows\CurrentVersion\Explorer\SyncRootManager'
    if (Test-Path -LiteralPath $syncRootManager) {
        foreach ($syncRootKey in @(Get-ChildItem -LiteralPath $syncRootManager -ErrorAction SilentlyContinue)) {
            $isOneDrive = $syncRootKey.PSChildName -match '(?i)OneDrive'
            if (-not $isOneDrive) {
                try {
                    $propertyValues = (Get-ItemProperty -LiteralPath $syncRootKey.PSPath -ErrorAction Stop).PSObject.Properties |
                        Where-Object { $_.Name -notmatch '^PS' } |
                        ForEach-Object { [string]$_.Value }
                    $isOneDrive = ($propertyValues -join ' ') -match '(?i)OneDrive'
                }
                catch { }
            }

            if ($isOneDrive) {
                Remove-RegistryKeySafe -Path $syncRootKey.PSPath
            }
        }
    }
}

function Set-UserInterfaceSettings {
    param([Parameter(Mandatory)][string]$HiveRoot)

    $advanced = Join-Path $HiveRoot 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    Set-RegistryValue -Path $advanced -Name 'TaskbarAl' -Value 0
    Set-RegistryValue -Path $advanced -Name 'ShowTaskViewButton' -Value 0
    Set-RegistryValue -Path $advanced -Name 'TaskbarDa' -Value 0
    Set-RegistryValue -Path $advanced -Name 'TaskbarMn' -Value 0
    Set-RegistryValue -Path $advanced -Name 'ShowCopilotButton' -Value 0

    $search = Join-Path $HiveRoot 'Software\Microsoft\Windows\CurrentVersion\Search'
    Set-RegistryValue -Path $search -Name 'SearchboxTaskbarMode' -Value 0

    $content = Join-Path $HiveRoot 'Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
    foreach ($name in @(
            'ContentDeliveryAllowed',
            'OemPreInstalledAppsEnabled',
            'PreInstalledAppsEnabled',
            'PreInstalledAppsEverEnabled',
            'SilentInstalledAppsEnabled',
            'SoftLandingEnabled',
            'SystemPaneSuggestionsEnabled',
            'SubscribedContent-310093Enabled',
            'SubscribedContent-338388Enabled',
            'SubscribedContent-338389Enabled'
        )) {
        Set-RegistryValue -Path $content -Name $name -Value 0
    }

    $copilotPolicy = Join-Path $HiveRoot 'Software\Policies\Microsoft\Windows\WindowsCopilot'
    Set-RegistryValue -Path $copilotPolicy -Name 'TurnOffWindowsCopilot' -Value 1

    $classicMenu = Join-Path $HiveRoot 'Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32'
    Set-RegistryValue -Path $classicMenu -Name '' -Value '' -Type String
}

function Invoke-ForProfile {
    param(
        [Parameter(Mandatory)]
        [object]$Profile,

        [Parameter(Mandatory)]
        [scriptblock]$Action
    )

    $hive = $null
    try {
        $hive = Mount-ProfileHive -Sid $Profile.Sid -NtUserDat $Profile.NtUserDat
        & $Action $hive.Root $Profile
    }
    finally {
        if ($hive) {
            Dismount-ProfileHive -Hive $hive
        }
    }
}

function Get-OneDriveSafetyAssessment {
    $results = [System.Collections.Generic.List[object]]::new()

    foreach ($profile in Get-ProfileRecords) {
        try {
            Invoke-ForProfile -Profile $profile -Action {
                param($hiveRoot, $profileRecord)

                foreach ($folder in Get-KnownFolderStates -HiveRoot $hiveRoot -ProfilePath $profileRecord.ProfilePath) {
                    if (-not $folder.IsOneDrive) {
                        continue
                    }

                    $hasContent = Test-DirectoryHasContent -Path $folder.CurrentPath
                    $placeholderCount = if ($hasContent) {
                        Get-CloudPlaceholderCount -Path $folder.CurrentPath
                    }
                    else {
                        0
                    }
                    $collisionCount = if ($hasContent) {
                        Get-MigrationCollisionCount -Source $folder.CurrentPath -Destination $folder.LocalPath
                    }
                    else {
                        0
                    }

                    $results.Add([pscustomobject]@{
                            Sid              = $profileRecord.Sid
                            ProfilePath      = $profileRecord.ProfilePath
                            Folder           = $folder.FolderName
                            CurrentPath      = $folder.CurrentPath
                            LocalPath        = $folder.LocalPath
                            HasContent       = $hasContent
                            PlaceholderCount = $placeholderCount
                            CollisionCount   = $collisionCount
                            HasConflictingValues = $folder.HasConflictingValues
                        })
                }
            }
        }
        catch {
            $results.Add([pscustomobject]@{
                    Sid              = $profile.Sid
                    ProfilePath      = $profile.ProfilePath
                    Folder           = 'Unknown'
                    CurrentPath      = $null
                    LocalPath        = $null
                    HasContent       = $true
                    PlaceholderCount = -1
                    CollisionCount   = -1
                    HasConflictingValues = $true
                    Error            = $_.Exception.Message
                })
        }
    }

    return @($results)
}

function Prepare-KnownFoldersForOneDriveRemoval {
    $assessment = @(Get-OneDriveSafetyAssessment)
    $blocking = @($assessment | Where-Object {
            ($_.HasConflictingValues -and $_.HasContent) -or
            ($_.HasContent -and (
                    -not $MigrateKnownFolders -or
                    $_.PlaceholderCount -ne 0 -or
                    $_.CollisionCount -ne 0 -or
                    ($_.PSObject.Properties.Name -contains 'Error')
                ))
        })

    foreach ($item in $assessment) {
        $message = "{0}: {1} redirected to '{2}', content={3}, placeholders={4}, collisions={5}, conflictingValues={6}" -f
            $item.ProfilePath, $item.Folder, $item.CurrentPath, $item.HasContent, $item.PlaceholderCount, $item.CollisionCount, $item.HasConflictingValues
        if ($item.PSObject.Properties.Name -contains 'Error') {
            $message += "; error=$($item.Error)"
        }

        if ($blocking -contains $item) {
            Add-Finding -Area 'OneDriveSafety' -Status 'Blocked' -Message $message
        }
        else {
            Add-Finding -Area 'OneDriveSafety' -Status 'Info' -Message $message
        }
    }

    if ($blocking.Count -gt 0) {
        Add-Finding -Area 'OneDriveSafety' -Status 'Blocked' -Message (
            'OneDrive uninstall was stopped to protect redirected data. Review the Audit report, hydrate/move the data, or rerun with -MigrateKnownFolders after confirming no cloud-only files.'
        )
        return $false
    }

    foreach ($profile in Get-ProfileRecords) {
        try {
            Invoke-ForProfile -Profile $profile -Action {
                param($hiveRoot, $profileRecord)

                foreach ($folder in Get-KnownFolderStates -HiveRoot $hiveRoot -ProfilePath $profileRecord.ProfilePath) {
                    if (-not $folder.IsOneDrive) {
                        continue
                    }

                    if ((Test-DirectoryHasContent -Path $folder.CurrentPath) -and $MigrateKnownFolders) {
                        Copy-KnownFolderContentSafely -Source $folder.CurrentPath -Destination $folder.LocalPath
                    }
                    Set-LocalKnownFolderPath -HiveRoot $hiveRoot -ProfilePath $profileRecord.ProfilePath `
                        -FolderName $folder.FolderName -RegistryNames $folder.RegistryNames
                }
            }
        }
        catch {
            Add-Finding -Area 'OneDriveSafety' -Status 'Fail' -Message "Failed to restore known folders for '$($profile.ProfilePath)': $($_.Exception.Message)"
            return $false
        }
    }

    $defaultProfile = Get-DefaultProfileRecord
    if ($defaultProfile) {
        try {
            Invoke-ForProfile -Profile $defaultProfile -Action {
                param($hiveRoot, $profileRecord)
                foreach ($folder in Get-KnownFolderStates -HiveRoot $hiveRoot -ProfilePath '%USERPROFILE%') {
                    if (-not $folder.IsOneDrive) {
                        continue
                    }
                    Set-LocalKnownFolderPath -HiveRoot $hiveRoot -ProfilePath '%USERPROFILE%' `
                        -FolderName $folder.FolderName -RegistryNames $folder.RegistryNames -UserShellOnly
                }
            }
        }
        catch {
            Add-Finding -Area 'OneDriveSafety' -Status 'Fail' -Message "Failed to configure the Default profile: $($_.Exception.Message)"
            return $false
        }
    }

    Add-Finding -Area 'OneDriveSafety' -Status 'Pass' -Message 'Known-folder safety checks passed and local paths are configured.'
    return $true
}

function Set-MachinePolicies {
    Set-RegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' -Name 'DisableWindowsConsumerFeatures' -Value 1
    Set-RegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' -Name 'DisableConsumerAccountStateContent' -Value 1
    Set-RegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent' -Name 'DisableCloudOptimizedContent' -Value 1
    Set-RegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' -Name 'AllowNewsAndInterests' -Value 0
    Set-RegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Chat' -Name 'ChatIcon' -Value 3
    Set-RegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' -Name 'TurnOffWindowsCopilot' -Value 1
    Set-RegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\SettingSync' -Name 'EnableWindowsBackup' -Value 0
    Add-Finding -Area 'MachinePolicy' -Status 'Pass' -Message 'Consumer content, Widgets, Chat, Copilot, and Windows Backup policies are configured.'
}

function Set-OneDriveBlockingPolicy {
    Set-RegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive' -Name 'DisableFileSyncNGSC' -Value 1
    Add-Finding -Area 'OneDrive' -Status 'Pass' -Message 'The supported OneDrive file-sync blocking policy is enabled.'
}

function Stop-OneDriveProcesses {
    foreach ($name in @('OneDrive.exe', 'OneDriveStandaloneUpdater.exe')) {
        if (-not $script:ApplyChanges) {
            Write-BaselineLog "WhatIf: stop process '$name'"
            continue
        }

        & taskkill.exe /IM $name /F 2>$null | Out-Null
    }
}

function Uninstall-OneDrive {
    Stop-OneDriveProcesses

    foreach ($path in @(
            'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
            'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\RunOnce'
        )) {
        Remove-RegistryValueSafe -Path $path -Name 'OneDrive'
        Remove-RegistryValueSafe -Path $path -Name 'OneDriveSetup'
    }

    $oneDriveAppPatterns = @('Microsoft.MicrosoftSkyDrive', 'Microsoft.OneDriveSync')
    foreach ($package in @(Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue | Where-Object {
                $_.Name -in $oneDriveAppPatterns
            })) {
        if ($script:ApplyChanges) {
            try {
                Remove-AppxPackage -Package $package.PackageFullName -AllUsers -ErrorAction Stop
                Write-BaselineLog "Removed OneDrive AppX '$($package.Name)'."
            }
            catch {
                Write-BaselineLog "Could not remove OneDrive AppX '$($package.Name)': $($_.Exception.Message)" -Level WARN
            }
        }
        else {
            Write-BaselineLog "WhatIf: remove OneDrive AppX '$($package.PackageFullName)'"
        }
    }

    foreach ($package in @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object {
                $_.DisplayName -in $oneDriveAppPatterns
            })) {
        if ($script:ApplyChanges) {
            try {
                Remove-AppxProvisionedPackage -Online -PackageName $package.PackageName -AllUsers -ErrorAction Stop | Out-Null
                Write-BaselineLog "Deprovisioned OneDrive AppX '$($package.DisplayName)'."
            }
            catch {
                Write-BaselineLog "Could not deprovision OneDrive AppX '$($package.DisplayName)': $($_.Exception.Message)" -Level WARN
            }
        }
        else {
            Write-BaselineLog "WhatIf: deprovision OneDrive AppX '$($package.PackageName)'"
        }
    }

    $setupCandidates = [System.Collections.Generic.List[string]]::new()
    foreach ($path in @(
            (Join-Path $env:SystemRoot 'SysWOW64\OneDriveSetup.exe'),
            (Join-Path $env:SystemRoot 'System32\OneDriveSetup.exe'),
            (Join-Path $env:ProgramFiles 'Microsoft OneDrive\OneDriveSetup.exe')
        )) {
        if ($path -and -not $setupCandidates.Contains($path)) {
            $setupCandidates.Add($path)
        }
    }

    foreach ($profile in Get-ProfileRecords) {
        foreach ($relativePath in @(
                'AppData\Local\Microsoft\OneDrive\Update\OneDriveSetup.exe',
                'AppData\Local\Microsoft\OneDrive\OneDriveSetup.exe'
            )) {
            $path = Join-Path $profile.ProfilePath $relativePath
            if (-not $setupCandidates.Contains($path)) {
                $setupCandidates.Add($path)
            }
        }
    }

    $defaultProfile = Get-DefaultProfileRecord
    if ($defaultProfile) {
        try {
            Invoke-ForProfile -Profile $defaultProfile -Action {
                param($hiveRoot, $profileRecord)
                Remove-OneDriveUserReferences -HiveRoot $hiveRoot
            }
        }
        catch {
            Write-BaselineLog "OneDrive registry cleanup failed for the Default profile: $($_.Exception.Message)" -Level WARN
        }
    }

    $ranInstaller = $false
    foreach ($setup in $setupCandidates) {
        if (-not (Test-Path -LiteralPath $setup -PathType Leaf)) {
            continue
        }

        $ranInstaller = $true
        if (-not $script:ApplyChanges) {
            Write-BaselineLog "WhatIf: run '$setup /uninstall'"
            continue
        }

        try {
            $process = Start-Process -FilePath $setup -ArgumentList '/uninstall' -Wait -PassThru -WindowStyle Hidden
            Write-BaselineLog "OneDrive uninstaller '$setup' exited with code $($process.ExitCode)."
        }
        catch {
            Write-BaselineLog "OneDrive uninstaller failed at '$setup': $($_.Exception.Message)" -Level WARN
        }
    }

    if (-not $ranInstaller) {
        Write-BaselineLog 'No OneDriveSetup.exe instance was found; continuing with residual cleanup.'
    }

    try {
        foreach ($task in @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object {
                    $_.TaskName -like '*OneDrive*' -or $_.TaskPath -like '*OneDrive*'
                })) {
            if ($script:ApplyChanges) {
                Unregister-ScheduledTask -TaskName $task.TaskName -TaskPath $task.TaskPath -Confirm:$false -ErrorAction SilentlyContinue
            }
            else {
                Write-BaselineLog "WhatIf: unregister scheduled task '$($task.TaskPath)$($task.TaskName)'"
            }
        }
    }
    catch {
        Write-BaselineLog "OneDrive scheduled-task cleanup failed: $($_.Exception.Message)" -Level WARN
    }

    $oneDriveClsid = '{018D5C66-4533-4307-9B53-224DE2ED1FE6}'
    foreach ($path in @(
            "HKLM:\SOFTWARE\Classes\CLSID\$oneDriveClsid",
            "HKLM:\SOFTWARE\Classes\Wow6432Node\CLSID\$oneDriveClsid"
        )) {
        Set-RegistryValue -Path $path -Name 'System.IsPinnedToNameSpaceTree' -Value 0
    }
    Remove-RegistryKeySafe -Path "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Desktop\NameSpace\$oneDriveClsid"
    Remove-RegistryKeySafe -Path "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Explorer\Desktop\NameSpace\$oneDriveClsid"

    foreach ($profile in Get-ProfileRecords) {
        try {
            Invoke-ForProfile -Profile $profile -Action {
                param($hiveRoot, $profileRecord)
                Remove-OneDriveUserReferences -HiveRoot $hiveRoot
            }
        }
        catch {
            Write-BaselineLog "OneDrive registry cleanup failed for '$($profile.ProfilePath)': $($_.Exception.Message)" -Level WARN
        }
    }

    $shortcutCandidates = [System.Collections.Generic.List[string]]::new()
    foreach ($root in @('C:\Users\Public', 'C:\Users\Default') + @((Get-ProfileRecords).ProfilePath)) {
        if (-not $root) {
            continue
        }
        foreach ($relativePath in @(
                'Desktop\OneDrive.lnk',
                'AppData\Roaming\Microsoft\Windows\Start Menu\Programs\OneDrive.lnk'
            )) {
            $shortcutCandidates.Add((Join-Path $root $relativePath))
        }
    }

    foreach ($shortcut in $shortcutCandidates) {
        if (-not (Test-Path -LiteralPath $shortcut)) {
            continue
        }
        if ($script:ApplyChanges) {
            Remove-Item -LiteralPath $shortcut -Force -ErrorAction SilentlyContinue
        }
        else {
            Write-BaselineLog "WhatIf: remove OneDrive shortcut '$shortcut'"
        }
    }

    Add-Finding -Area 'OneDrive' -Status 'Pass' -Message 'OneDrive uninstall and shell-reference cleanup completed. User data folders were not deleted.'
}

function Test-AppRemovalTarget {
    param([Parameter(Mandatory)][string]$Name)

    foreach ($pattern in $script:RemoveAppPatterns) {
        if ($Name -like $pattern) {
            return $true
        }
    }
    return $false
}

function Remove-BusinessUnnecessaryApps {
    $removed = 0
    $failed = 0

    $installedPackages = @(Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue | Where-Object {
            Test-AppRemovalTarget -Name $_.Name
        })

    foreach ($package in $installedPackages) {
        if (-not $script:ApplyChanges) {
            Write-BaselineLog "WhatIf: remove installed AppX '$($package.PackageFullName)'"
            continue
        }

        try {
            Remove-AppxPackage -Package $package.PackageFullName -AllUsers -ErrorAction Stop
            $removed++
            Write-BaselineLog "Removed installed AppX '$($package.Name)'."
        }
        catch {
            $failed++
            Write-BaselineLog "Could not remove installed AppX '$($package.Name)': $($_.Exception.Message)" -Level WARN
        }
    }

    $provisionedPackages = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object {
            Test-AppRemovalTarget -Name $_.DisplayName
        })

    foreach ($package in $provisionedPackages) {
        if (-not $script:ApplyChanges) {
            Write-BaselineLog "WhatIf: deprovision AppX '$($package.PackageName)'"
            continue
        }

        try {
            Remove-AppxProvisionedPackage -Online -PackageName $package.PackageName -AllUsers -ErrorAction Stop | Out-Null
            $removed++
            Write-BaselineLog "Deprovisioned AppX '$($package.DisplayName)'."
        }
        catch {
            $failed++
            Write-BaselineLog "Could not deprovision AppX '$($package.DisplayName)': $($_.Exception.Message)" -Level WARN
        }
    }

    if ($failed -gt 0) {
        Add-Finding -Area 'AppCleanup' -Status 'Warning' -Message "Removed $removed package entries; $failed removals failed and may require another pass."
    }
    else {
        Add-Finding -Area 'AppCleanup' -Status 'Pass' -Message "Removed $removed installed/provisioned package entries from the business-safe list."
    }
}

function Invoke-PowerCfg {
    param(
        [Parameter(Mandatory)]
        [string[]]$Arguments,

        [switch]$NonFatal
    )

    if (-not $script:ApplyChanges) {
        Write-BaselineLog "WhatIf: powercfg.exe $($Arguments -join ' ')"
        return $true
    }

    $output = & powercfg.exe @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) {
        $message = "powercfg.exe $($Arguments -join ' ') failed: $($output -join ' ')"
        if ($NonFatal) {
            Write-BaselineLog $message -Level WARN
            return $false
        }
        throw $message
    }
    return $true
}

function Set-PowerBaseline {
    $hibernateApplied = Invoke-PowerCfg -Arguments @('/hibernate', 'off') -NonFatal
    $standbyApplied = Invoke-PowerCfg -Arguments @('/setacvalueindex', 'SCHEME_CURRENT', 'SUB_SLEEP', 'STANDBYIDLE', '0') -NonFatal
    $hibernateTimeoutApplied = Invoke-PowerCfg -Arguments @('/setacvalueindex', 'SCHEME_CURRENT', 'SUB_SLEEP', 'HIBERNATEIDLE', '0') -NonFatal
    $lidAcApplied = Invoke-PowerCfg -Arguments @('/setacvalueindex', 'SCHEME_CURRENT', 'SUB_BUTTONS', 'LIDACTION', '0') -NonFatal
    $lidDcApplied = Invoke-PowerCfg -Arguments @('/setdcvalueindex', 'SCHEME_CURRENT', 'SUB_BUTTONS', 'LIDACTION', '1') -NonFatal
    $schemeActivated = Invoke-PowerCfg -Arguments @('/setactive', 'SCHEME_CURRENT') -NonFatal

    if ($hibernateApplied -and $standbyApplied -and $hibernateTimeoutApplied -and $lidAcApplied -and $lidDcApplied -and $schemeActivated) {
        Add-Finding -Area 'Power' -Status 'Pass' -Message 'Hibernate is disabled; AC sleep is Never; AC lid action is Do nothing; battery lid action is Sleep.'
    }
    else {
        Add-Finding -Area 'Power' -Status 'Warning' -Message 'Core power settings applied, but this device did not expose one or more lid settings.'
    }
}

function Install-LocalCopyAndUserTask {
    if (-not $script:ApplyChanges) {
        Write-BaselineLog "WhatIf: copy script to '$script:InstalledScript' and register '$script:TaskPath$script:TaskName'."
        return
    }

    if (-not (Test-Path -LiteralPath $script:StateRoot)) {
        New-Item -ItemType Directory -Path $script:StateRoot -Force | Out-Null
    }

    $sourceCandidate = $script:SourceScriptPath
    if ([string]::IsNullOrWhiteSpace($sourceCandidate) -and -not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
        $sourceCandidate = Join-Path $PSScriptRoot 'Set-MonteRosaWindowsBaseline.ps1'
    }

    if (-not [string]::IsNullOrWhiteSpace($sourceCandidate) -and (Test-Path -LiteralPath $sourceCandidate -PathType Leaf)) {
        $sourcePath = [IO.Path]::GetFullPath($sourceCandidate)
        $destinationPath = [IO.Path]::GetFullPath($script:InstalledScript)
        if (-not $sourcePath.Equals($destinationPath, [StringComparison]::OrdinalIgnoreCase)) {
            Copy-Item -LiteralPath $sourcePath -Destination $destinationPath -Force
        }
    }
    if (-not (Test-Path -LiteralPath $script:InstalledScript -PathType Leaf)) {
        throw "Unable to stage the local user-phase script at '$script:InstalledScript'."
    }

    $powerShellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $arguments = "-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$script:InstalledScript`" -Mode User"
    $action = New-ScheduledTaskAction -Execute $powerShellPath -Argument $arguments
    $trigger = New-ScheduledTaskTrigger -AtLogOn
    $principal = New-ScheduledTaskPrincipal -GroupId 'S-1-5-32-545' -RunLevel Limited
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 5)

    Register-ScheduledTask -TaskName $script:TaskName -TaskPath $script:TaskPath -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
    Add-Finding -Area 'UserSettings' -Status 'Pass' -Message 'The local script copy and per-user logon enforcement task are installed.'
}

function Set-AllUserInterfaceSettings {
    foreach ($profile in Get-ProfileRecords) {
        try {
            Invoke-ForProfile -Profile $profile -Action {
                param($hiveRoot, $profileRecord)
                Set-UserInterfaceSettings -HiveRoot $hiveRoot
            }
        }
        catch {
            Add-Finding -Area 'UserSettings' -Status 'Warning' -Message "Could not configure '$($profile.ProfilePath)': $($_.Exception.Message)"
        }
    }

    $defaultProfile = Get-DefaultProfileRecord
    if ($defaultProfile) {
        try {
            Invoke-ForProfile -Profile $defaultProfile -Action {
                param($hiveRoot, $profileRecord)
                Set-UserInterfaceSettings -HiveRoot $hiveRoot
            }
        }
        catch {
            Add-Finding -Area 'UserSettings' -Status 'Warning' -Message "Could not configure the Default profile: $($_.Exception.Message)"
        }
    }
}

function Set-CurrentUserInterfaceSettings {
    Set-UserInterfaceSettings -HiveRoot 'HKCU:'
    $oneDrivePolicy = Get-RegistryPropertyValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive' -Name 'DisableFileSyncNGSC'
    if ([int]$oneDrivePolicy -eq 1) {
        Remove-OneDriveUserReferences -HiveRoot 'HKCU:'
    }
    Add-Finding -Area 'UserSettings' -Status 'Pass' -Message "User settings applied for '$env:USERNAME'. They take effect after Explorer restarts or at next sign-in."
}

function Get-OobeState {
    $setup = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\Setup' -ErrorAction SilentlyContinue
    $registrySignal = $false
    if ($setup) {
        $oobeProperty = $setup.PSObject.Properties['OOBEInProgress']
        $setupProperty = $setup.PSObject.Properties['SystemSetupInProgress']
        $registrySignal =
            ($oobeProperty -and [int]$oobeProperty.Value -eq 1) -or
            ($setupProperty -and [int]$setupProperty.Value -eq 1)
    }

    $networkFlowSignal = $null -ne (Get-Process -Name 'oobenetworkconnectionflow' -ErrorAction SilentlyContinue)
    $cloudExperienceSignal = $null -ne (Get-Process -Name 'CloudExperienceHost' -ErrorAction SilentlyContinue)
    $processSignal = $networkFlowSignal -or $cloudExperienceSignal
    $defaultUserSignal = Test-Path -LiteralPath 'C:\Users\defaultuser0'

    return [pscustomobject]@{
        IsOobe            = $registrySignal -or $networkFlowSignal -or ($cloudExperienceSignal -and $defaultUserSignal)
        RegistrySignal    = $registrySignal
        ProcessSignal     = $processSignal
        DefaultUserSignal = $defaultUserSignal
    }
}

function Test-JoinedOrRegistered {
    if (Test-Path -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\CloudDomainJoin\JoinInfo') {
        $joinKeys = @(Get-ChildItem -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\CloudDomainJoin\JoinInfo' -ErrorAction SilentlyContinue)
        if ($joinKeys.Count -gt 0) {
            return $true
        }
    }

    try {
        $status = (& "$env:SystemRoot\System32\dsregcmd.exe" /status 2>$null | Out-String)
        if ($status -match '(?im)^\s*(AzureAdJoined|DomainJoined|WorkplaceJoined)\s*:\s*YES\s*$') {
            return $true
        }
    }
    catch { }

    return $false
}

function Test-MdmEnrollment {
    $enrollmentRoot = 'HKLM:\SOFTWARE\Microsoft\Enrollments'
    if (-not (Test-Path -LiteralPath $enrollmentRoot)) {
        return $false
    }

    foreach ($key in Get-ChildItem -LiteralPath $enrollmentRoot -ErrorAction SilentlyContinue) {
        $properties = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction SilentlyContinue
        if (-not $properties) {
            continue
        }

        $providerId = [string](Get-RegistryPropertyValue -Path $key.PSPath -Name 'ProviderID')
        $discoveryUrl = [string](Get-RegistryPropertyValue -Path $key.PSPath -Name 'DiscoveryServiceFullURL')
        $upn = [string](Get-RegistryPropertyValue -Path $key.PSPath -Name 'UPN')
        if (
            $providerId -match '(?i)MS DM Server|Intune' -or
            $discoveryUrl -match '(?i)manage\.microsoft\.com|enrollment' -or
            -not [string]::IsNullOrWhiteSpace($upn)
        ) {
            return $true
        }
    }

    return $false
}

function Test-AutopilotProfilePresent {
    $diagnosticPaths = @(
        'HKLM:\SOFTWARE\Microsoft\Provisioning\Diagnostics\Autopilot',
        'HKLM:\SOFTWARE\Microsoft\Provisioning\AutopilotPolicyCache'
    )

    foreach ($path in $diagnosticPaths) {
        if (-not (Test-Path -LiteralPath $path)) {
            continue
        }

        $item = Get-ItemProperty -LiteralPath $path -ErrorAction SilentlyContinue
        if ($item) {
            foreach ($name in @(
                    'CloudAssignedTenantId',
                    'CloudAssignedTenantDomain',
                    'CloudAssignedProfileName',
                    'CloudAssignedAadServerData',
                    'TenantId'
                )) {
                $property = $item.PSObject.Properties[$name]
                if ($property -and -not [string]::IsNullOrWhiteSpace([string]$property.Value)) {
                    return $true
                }
            }
        }

        if (@(Get-ChildItem -LiteralPath $path -ErrorAction SilentlyContinue).Count -gt 0) {
            return $true
        }
    }

    return $false
}

function Invoke-OobeNetworkBypassIfEligible {
    if (-not $EnableOobeNetworkBypass) {
        Write-BaselineLog 'OOBE network bypass was not requested.'
        return
    }

    $oobe = Get-OobeState
    if (-not $oobe.IsOobe) {
        Add-Finding -Area 'OOBE' -Status 'Info' -Message 'Network bypass was requested but Windows is not in OOBE; no action was taken.'
        return
    }

    if (Test-JoinedOrRegistered) {
        Add-Finding -Area 'OOBE' -Status 'Blocked' -Message 'Network bypass was suppressed because this device is already joined or registered.'
        return
    }

    if (Test-MdmEnrollment) {
        Add-Finding -Area 'OOBE' -Status 'Blocked' -Message 'Network bypass was suppressed because an MDM enrollment is present.'
        return
    }

    if (Test-AutopilotProfilePresent) {
        Add-Finding -Area 'OOBE' -Status 'Blocked' -Message 'Network bypass was suppressed because an Autopilot profile or tenant assignment is present.'
        return
    }

    if ($script:CriticalFailure) {
        Add-Finding -Area 'OOBE' -Status 'Blocked' -Message 'Network bypass was suppressed because the baseline did not complete safely.'
        return
    }

    Set-RegistryValue -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\OOBE' -Name 'BypassNRO' -Value 1
    Add-Finding -Area 'OOBE' -Status 'Pass' -Message 'BypassNRO was staged. Microsoft may remove this undocumented behavior in future Windows builds.'
    Save-BaselineReport -ReportType 'Apply'

    if ($NoRestart -or -not $script:ApplyChanges) {
        Write-BaselineLog 'OOBE restart was suppressed by NoRestart or WhatIf.'
        return
    }

    Write-BaselineLog 'Restarting in 10 seconds so OOBE can expose the offline setup path.'
    & shutdown.exe /r /t 10 /c 'Monte Rosa Windows baseline completed; restarting OOBE.' /f | Out-Null
}

function Get-BaselineSnapshot {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
    $computerSystem = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue
    $oobe = Get-OobeState
    $oneDriveAssessment = @(Get-OneDriveSafetyAssessment)
    $installedTargets = @(Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue | Where-Object {
            Test-AppRemovalTarget -Name $_.Name
        } | Select-Object Name, PackageFullName)
    $provisionedTargets = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object {
            Test-AppRemovalTarget -Name $_.DisplayName
        } | Select-Object DisplayName, PackageName)

    return [pscustomobject]@{
        Timestamp              = (Get-Date).ToString('o')
        ScriptVersion          = $script:Version
        Mode                   = $Mode
        ComputerName           = $env:COMPUTERNAME
        Manufacturer           = $computerSystem.Manufacturer
        Model                  = $computerSystem.Model
        OsCaption              = $os.Caption
        OsVersion              = $os.Version
        OsBuild                = $os.BuildNumber
        Oobe                   = $oobe
        JoinedOrRegistered     = Test-JoinedOrRegistered
        MdmEnrollment          = Test-MdmEnrollment
        AutopilotProfile       = Test-AutopilotProfilePresent
        OneDriveProcessRunning = $null -ne (Get-Process -Name OneDrive -ErrorAction SilentlyContinue)
        OneDrivePolicy         = Get-RegistryPropertyValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive' -Name 'DisableFileSyncNGSC'
        KnownFolderAssessment  = $oneDriveAssessment
        InstalledRemoveTargets = $installedTargets
        ProvisionedTargets     = $provisionedTargets
        Findings               = @($script:Findings)
    }
}

function Save-BaselineReport {
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Audit', 'Apply', 'Validate')]
        [string]$ReportType
    )

    try {
        if (-not (Test-Path -LiteralPath $script:StateRoot)) {
            New-Item -ItemType Directory -Path $script:StateRoot -Force | Out-Null
        }

        $timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $reportPath = Join-Path $script:StateRoot "$ReportType-$timestamp.json"
        Get-BaselineSnapshot | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $reportPath -Encoding UTF8
        Write-BaselineLog "$ReportType report saved to '$reportPath'."
        return $reportPath
    }
    catch {
        Write-BaselineLog "Unable to save $ReportType report: $($_.Exception.Message)" -Level WARN
        return $null
    }
}

function Set-CompletionMarker {
    param([ValidateSet('Complete', 'Blocked')][string]$State)

    Set-RegistryValue -Path $script:RegistryRoot -Name 'State' -Value $State -Type String
    Set-RegistryValue -Path $script:RegistryRoot -Name 'Version' -Value $script:Version -Type String
    Set-RegistryValue -Path $script:RegistryRoot -Name 'LastRunUtc' -Value ([DateTime]::UtcNow.ToString('o')) -Type String
}

function Test-BaselineCompliance {
    $compliant = $true

    $oneDrivePolicy = Get-RegistryPropertyValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive' -Name 'DisableFileSyncNGSC'
    if ([int]$oneDrivePolicy -eq 1) {
        Add-Finding -Area 'Validation' -Status 'Pass' -Message 'OneDrive file sync is blocked by machine policy.'
    }
    else {
        Add-Finding -Area 'Validation' -Status 'Fail' -Message 'OneDrive blocking policy is missing.'
        $compliant = $false
    }

    if ($null -eq (Get-Process -Name OneDrive -ErrorAction SilentlyContinue)) {
        Add-Finding -Area 'Validation' -Status 'Pass' -Message 'OneDrive.exe is not running.'
    }
    else {
        Add-Finding -Area 'Validation' -Status 'Fail' -Message 'OneDrive.exe is still running.'
        $compliant = $false
    }

    $oneDriveExecutables = [System.Collections.Generic.List[string]]::new()
    $oneDriveExecutables.Add((Join-Path $env:ProgramFiles 'Microsoft OneDrive\OneDrive.exe'))
    foreach ($profile in Get-ProfileRecords) {
        $oneDriveExecutables.Add((Join-Path $profile.ProfilePath 'AppData\Local\Microsoft\OneDrive\OneDrive.exe'))
    }
    $remainingExecutables = @($oneDriveExecutables | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf })
    if ($remainingExecutables.Count -eq 0) {
        Add-Finding -Area 'Validation' -Status 'Pass' -Message 'No installed OneDrive.exe instance was found.'
    }
    else {
        Add-Finding -Area 'Validation' -Status 'Fail' -Message "OneDrive executable paths remain: $($remainingExecutables -join ', ')"
        $compliant = $false
    }

    $remainingRedirects = @(Get-OneDriveSafetyAssessment)
    if ($remainingRedirects.Count -eq 0) {
        Add-Finding -Area 'Validation' -Status 'Pass' -Message 'No assessed user known folder points into OneDrive.'
    }
    else {
        Add-Finding -Area 'Validation' -Status 'Fail' -Message "OneDrive known-folder redirects remain for $($remainingRedirects.Count) profile folder entries."
        $compliant = $false
    }

    $remainingProvisioned = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object {
            Test-AppRemovalTarget -Name $_.DisplayName
        })
    if ($remainingProvisioned.Count -eq 0) {
        Add-Finding -Area 'Validation' -Status 'Pass' -Message 'No targeted provisioned applications remain.'
    }
    else {
        Add-Finding -Area 'Validation' -Status 'Warning' -Message "Targeted provisioned applications remaining: $($remainingProvisioned.DisplayName -join ', ')"
    }

    foreach ($test in @(
            @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh'; Name = 'AllowNewsAndInterests'; Expected = 0; Label = 'Widgets disabled' },
            @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Chat'; Name = 'ChatIcon'; Expected = 3; Label = 'Chat hidden' },
            @{ Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'; Name = 'DisableWindowsConsumerFeatures'; Expected = 1; Label = 'Consumer features disabled' }
        )) {
        $actual = Get-RegistryPropertyValue -Path $test.Path -Name $test.Name
        if ($null -ne $actual -and [int]$actual -eq [int]$test.Expected) {
            Add-Finding -Area 'Validation' -Status 'Pass' -Message $test.Label
        }
        else {
            Add-Finding -Area 'Validation' -Status 'Fail' -Message "$($test.Label): expected $($test.Expected), found '$actual'."
            $compliant = $false
        }
    }

    if (Test-Path -LiteralPath $script:InstalledScript -PathType Leaf) {
        Add-Finding -Area 'Validation' -Status 'Pass' -Message 'The local user-phase script is installed.'
    }
    else {
        Add-Finding -Area 'Validation' -Status 'Fail' -Message "The local user-phase script is missing at '$script:InstalledScript'."
        $compliant = $false
    }

    $userTask = Get-ScheduledTask -TaskName $script:TaskName -TaskPath $script:TaskPath -ErrorAction SilentlyContinue
    if ($userTask) {
        Add-Finding -Area 'Validation' -Status 'Pass' -Message 'The per-user baseline task is registered.'
    }
    else {
        Add-Finding -Area 'Validation' -Status 'Fail' -Message 'The per-user baseline task is missing.'
        $compliant = $false
    }

    $hibernateEnabled = Get-RegistryPropertyValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' -Name 'HibernateEnabled'
    if ($null -ne $hibernateEnabled -and [int]$hibernateEnabled -eq 0) {
        Add-Finding -Area 'Validation' -Status 'Pass' -Message 'Hibernation is disabled.'
    }
    else {
        Add-Finding -Area 'Validation' -Status 'Fail' -Message "Hibernation remains enabled (HibernateEnabled='$hibernateEnabled')."
        $compliant = $false
    }

    $standbyQuery = (& powercfg.exe /query SCHEME_CURRENT SUB_SLEEP STANDBYIDLE 2>$null | Out-String)
    $acMatch = [regex]::Match($standbyQuery, '(?im)Current AC Power Setting Index:\s+0x([0-9a-f]+)')
    if ($acMatch.Success -and [Convert]::ToUInt32($acMatch.Groups[1].Value, 16) -eq 0) {
        Add-Finding -Area 'Validation' -Status 'Pass' -Message 'AC idle sleep is set to Never.'
    }
    else {
        Add-Finding -Area 'Validation' -Status 'Fail' -Message 'Unable to confirm that AC idle sleep is set to Never.'
        $compliant = $false
    }

    return $compliant
}

# Main
Initialize-Logging
Write-BaselineLog "Windows baseline starting. Version=$script:Version Mode=$Mode WhatIf=$([bool]$WhatIfPreference)"

try {
    if ($Mode -eq 'User') {
        Set-CurrentUserInterfaceSettings
        exit 0
    }

    if (-not (Test-IsAdministrator)) {
        throw 'Run this script from an elevated 64-bit PowerShell session or as Intune SYSTEM.'
    }
    Assert-SupportedEnvironment

    if ($Mode -eq 'Audit') {
        $assessment = @(Get-OneDriveSafetyAssessment)
        foreach ($item in $assessment) {
            $status = if ($item.HasContent) { 'Warning' } else { 'Info' }
            $message = (
                "{0}: {1} redirected to '{2}', content={3}, placeholders={4}, collisions={5}, conflictingValues={6}" -f
                $item.ProfilePath, $item.Folder, $item.CurrentPath, $item.HasContent, $item.PlaceholderCount, $item.CollisionCount, $item.HasConflictingValues
            )
            if ($item.PSObject.Properties.Name -contains 'Error') {
                $message += "; error=$($item.Error)"
            }
            Add-Finding -Area 'OneDriveSafety' -Status $status -Message $message
        }
        Save-BaselineReport -ReportType 'Audit' | Out-Null
        Write-BaselineLog 'Audit completed. No configuration changes were made.'
        exit 0
    }

    if ($Mode -eq 'Validate') {
        $isCompliant = Test-BaselineCompliance
        Save-BaselineReport -ReportType 'Validate' | Out-Null
        if ($isCompliant) {
            Write-BaselineLog 'Validation completed successfully.'
            exit 0
        }
        Write-BaselineLog 'Validation found one or more noncompliant settings.' -Level ERROR
        exit 1
    }

    Save-BaselineReport -ReportType 'Audit' | Out-Null
    Install-LocalCopyAndUserTask
    Set-MachinePolicies
    Remove-BusinessUnnecessaryApps
    Set-AllUserInterfaceSettings
    Set-PowerBaseline

    $knownFoldersSafe = Prepare-KnownFoldersForOneDriveRemoval
    if ($knownFoldersSafe) {
        Set-OneDriveBlockingPolicy
        Uninstall-OneDrive
    }
    else {
        $script:CriticalFailure = $true
        Add-Finding -Area 'OneDrive' -Status 'Blocked' -Message 'OneDrive remains installed and enabled so redirected data can be reviewed safely.'
    }

    if ($script:CriticalFailure) {
        Set-CompletionMarker -State 'Blocked'
    }
    else {
        Set-CompletionMarker -State 'Complete'
    }

    Save-BaselineReport -ReportType 'Apply' | Out-Null
    Invoke-OobeNetworkBypassIfEligible

    if ($script:CriticalFailure) {
        Write-BaselineLog 'Baseline completed with a safety block. Review the report before rerunning.' -Level ERROR
        exit 2
    }

    Write-BaselineLog 'Windows baseline completed successfully.'
    exit 0
}
catch {
    $script:CriticalFailure = $true
    Add-Finding -Area 'Script' -Status 'Fail' -Message $_.Exception.Message
    try {
        Set-CompletionMarker -State 'Blocked'
        Save-BaselineReport -ReportType 'Apply' | Out-Null
    }
    catch { }
    exit 1
}
