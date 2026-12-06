#Requires -Version 5.1
<#
.SYNOPSIS
    Creates or reuses Intune Settings Catalog and custom device configuration policies for initial UX pilot.

.DESCRIPTION
    Uses Microsoft Graph (via Ensure-M365Admin.ps1) to deploy Core UX, taskbar, and Office pin policies
    to a pilot group. Idempotent: reuses policies that already exist by display name.

.NOTES
    Requires Graph permissions for device management configuration. Set `$OrgLabel` for policy name prefixes.
    Not for production Autopilot groups unless explicitly intended.
#>
[CmdletBinding()]
param(
    [string]$GroupName = 'Your Org Intune Pilot Group',
    [string]$OrgLabel = 'Your Org',
    [string]$M365AuthScriptPath = (Join-Path $PSScriptRoot '..\Ensure-M365Admin.ps1')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $M365AuthScriptPath)) {
    throw "M365 authentication helper not found: $M365AuthScriptPath"
}
& $M365AuthScriptPath | Out-Null

$graph = 'https://graph.microsoft.com/beta/deviceManagement'

$escapedGroup = $GroupName.Replace("'", "''")
$groupMatches = @((Invoke-MgGraphRequest -Method GET -Uri "https://graph.microsoft.com/v1.0/groups?`$filter=displayName eq '$escapedGroup'&`$select=id,displayName").value)
if ($groupMatches.Count -ne 1) {
    throw "Expected exactly one group named '$GroupName'; found $($groupMatches.Count)."
}
$group = $groupMatches[0]

Add-Type -AssemblyName System.Web.Extensions
$script:JsonSerializer = [System.Web.Script.Serialization.JavaScriptSerializer]::new()
$script:JsonSerializer.MaxJsonLength = 1048576
$script:JsonSerializer.RecursionLimit = 100

function ConvertTo-SafeJson {
    param([Parameter(Mandatory)][object]$InputObject)
    $script:JsonSerializer.Serialize($InputObject)
}

function Get-ConfigurationPolicyByName {
    param([string]$Name)
    $escaped = $Name.Replace("'", "''")
    $uri = "$graph/configurationPolicies?`$filter=name eq '$escaped'&`$select=id,name"
    @((Invoke-MgGraphRequest -Method GET -Uri $uri).value) | Select-Object -First 1
}

function New-ConfigurationPolicy {
    param([hashtable]$Body)
    $existing = Get-ConfigurationPolicyByName -Name $Body.name
    if ($existing) {
        Write-Host "Reusing existing Settings Catalog policy: $($existing.name) [$($existing.id)]" -ForegroundColor Yellow
        return $existing
    }
    Invoke-MgGraphRequest -Method POST -Uri "$graph/configurationPolicies" `
        -Body (ConvertTo-SafeJson -InputObject $Body) -ContentType 'application/json'
}

function Set-ConfigurationPolicyAssignment {
    param(
        [string]$PolicyId,
        [string]$GroupId,
        [string]$FilterId = ''
    )
    $existing = @((Invoke-MgGraphRequest -Method GET -Uri "$graph/configurationPolicies/$PolicyId/assignments").value |
        Where-Object {
            $_.target.groupId -eq $GroupId -and
            ([string]$_.target.deviceAndAppManagementAssignmentFilterId) -eq $FilterId
        })
    if ($existing.Count) {
        Write-Host "Assignment already present for configuration policy $PolicyId." -ForegroundColor Yellow
        return
    }

    $target = @{
        '@odata.type' = '#microsoft.graph.groupAssignmentTarget'
        groupId = $GroupId
    }
    if ($FilterId) {
        $target.deviceAndAppManagementAssignmentFilterType = 'include'
        $target.deviceAndAppManagementAssignmentFilterId = $FilterId
    }
    $body = @{ assignments = @(@{ target = $target }) } | ConvertTo-Json -Depth 10
    Invoke-MgGraphRequest -Method POST -Uri "$graph/configurationPolicies/$PolicyId/assign" `
        -Body $body -ContentType 'application/json' | Out-Null
}

function Get-CustomProfileByName {
    param([string]$Name)
    $escaped = $Name.Replace("'", "''")
    $uri = "$graph/deviceConfigurations?`$filter=displayName eq '$escaped'&`$select=id,displayName"
    @((Invoke-MgGraphRequest -Method GET -Uri $uri).value) | Select-Object -First 1
}

function New-CustomProfile {
    param([hashtable]$Body)
    $existing = Get-CustomProfileByName -Name $Body.displayName
    if ($existing) {
        Write-Host "Reusing existing custom profile: $($existing.displayName) [$($existing.id)]" -ForegroundColor Yellow
        return $existing
    }
    Invoke-MgGraphRequest -Method POST -Uri "$graph/deviceConfigurations" `
        -Body (ConvertTo-SafeJson -InputObject $Body) -ContentType 'application/json'
}

function Set-CustomProfileAssignment {
    param(
        [string]$ProfileId,
        [string]$GroupId,
        [string]$FilterId = ''
    )
    $existing = @((Invoke-MgGraphRequest -Method GET -Uri "$graph/deviceConfigurations/$ProfileId/assignments").value |
        Where-Object {
            $_.target.groupId -eq $GroupId -and
            ([string]$_.target.deviceAndAppManagementAssignmentFilterId) -eq $FilterId
        })
    if ($existing.Count) {
        Write-Host "Assignment already present for custom profile $ProfileId." -ForegroundColor Yellow
        return
    }

    $target = @{
        '@odata.type' = '#microsoft.graph.groupAssignmentTarget'
        groupId = $GroupId
    }
    if ($FilterId) {
        $target.deviceAndAppManagementAssignmentFilterType = 'include'
        $target.deviceAndAppManagementAssignmentFilterId = $FilterId
    }
    $body = @{
        assignments = @(
            @{
                target = $target
            }
        )
    } | ConvertTo-Json -Depth 10
    Invoke-MgGraphRequest -Method POST -Uri "$graph/deviceConfigurations/$ProfileId/assign" `
        -Body $body -ContentType 'application/json' | Out-Null
}

function Get-OrCreateOfficeFilter {
    $name = "$OrgLabel - Windows 11 24H2 and 25H2"
    # assignmentFilters does not reliably support OData displayName filters.
    $existing = @((Invoke-MgGraphRequest -Method GET -Uri "$graph/assignmentFilters").value |
        Where-Object { $_.displayName -eq $name }) | Select-Object -First 1
    if ($existing) { return $existing }

    $body = @{
        displayName = $name
        description = 'Any Windows 11 version. Windows 10 builds are 10.0.1 and are excluded.'
        platform = 'windows10AndLater'
        rule = '(device.osVersion -startsWith "10.0.2") or (device.osVersion -startsWith "10.0.3") or (device.osVersion -startsWith "10.0.4") or (device.osVersion -startsWith "10.0.5") or (device.osVersion -startsWith "10.0.6") or (device.osVersion -startsWith "10.0.7") or (device.osVersion -startsWith "10.0.8") or (device.osVersion -startsWith "10.0.9")'
        roleScopeTags = @('0')
    }
    Invoke-MgGraphRequest -Method POST -Uri "$graph/assignmentFilters" `
        -Body (ConvertTo-SafeJson -InputObject $body) -ContentType 'application/json'
}

$corePolicy = New-ConfigurationPolicy -Body @{
    name = "$OrgLabel - Windows 11 Core UX"
    description = 'Disables Widgets and OneDrive file sync. Pilot only; not assigned to Autopilot production.'
    platforms = 'windows10'
    technologies = 'mdm'
    roleScopeTagIds = @('0')
    settings = @(
        @{
            settingInstance = @{
                '@odata.type' = '#microsoft.graph.deviceManagementConfigurationChoiceSettingInstance'
                settingDefinitionId = 'device_vendor_msft_policy_config_newsandinterests_allownewsandinterests'
                choiceSettingValue = @{
                    '@odata.type' = '#microsoft.graph.deviceManagementConfigurationChoiceSettingValue'
                    value = 'device_vendor_msft_policy_config_newsandinterests_allownewsandinterests_0'
                    children = @()
                }
            }
        },
        @{
            settingInstance = @{
                '@odata.type' = '#microsoft.graph.deviceManagementConfigurationChoiceSettingInstance'
                settingDefinitionId = 'device_vendor_msft_policy_config_system_disableonedrivefilesync'
                choiceSettingValue = @{
                    '@odata.type' = '#microsoft.graph.deviceManagementConfigurationChoiceSettingValue'
                    value = 'device_vendor_msft_policy_config_system_disableonedrivefilesync_1'
                    children = @()
                }
            }
        }
    )
}
Set-ConfigurationPolicyAssignment -PolicyId $corePolicy.id -GroupId $group.id

# HideTaskViewButton is a supported CSP but is not currently exposed in Settings
# Catalog. Keep it in its own custom profile rather than falling back to HKCU.
$taskViewProfile = New-CustomProfile -Body @{
    '@odata.type' = '#microsoft.graph.windows10CustomConfiguration'
    displayName = "$OrgLabel - Windows 11 Hide Task View"
    description = 'Supported Start CSP. Pilot only; Windows 11 22H2 and later.'
    omaSettings = @(
        @{
            '@odata.type' = '#microsoft.graph.omaSettingInteger'
            displayName = 'Hide the TaskView button'
            description = 'Hides Task View and disables its Settings toggle.'
            omaUri = './Device/Vendor/MSFT/Policy/Config/Start/HideTaskViewButton'
            value = 1
        }
    )
}
Set-CustomProfileAssignment -ProfileId $taskViewProfile.id -GroupId $group.id

$layoutXml = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'TaskbarLayout.xml'))
$officePolicy = New-CustomProfile -Body @{
    '@odata.type' = '#microsoft.graph.windows10CustomConfiguration'
    displayName = "$OrgLabel - Office Taskbar Pins"
    description = 'Pins the new Outlook, Word, Excel, PowerPoint, and Teams. Does not pin Outlook (classic). PinGeneration allows user unpinning.'
    omaSettings = @(
        @{
            '@odata.type' = '#microsoft.graph.omaSettingString'
            displayName = 'Office taskbar layout'
            description = 'Supported Start/StartLayout CSP with PinGeneration.'
            omaUri = './Device/Vendor/MSFT/Policy/Config/Start/StartLayout'
            value = $layoutXml
        }
    )
}
$officeFilter = Get-OrCreateOfficeFilter
Set-CustomProfileAssignment -ProfileId $officePolicy.id -GroupId $group.id -FilterId $officeFilter.id

$result = [ordered]@{
    Group = @{ id = $group.id; displayName = $group.displayName }
    CoreUxPolicy = @{ id = $corePolicy.id; name = $corePolicy.name }
    TaskViewProfile = @{ id = $taskViewProfile.id; name = $taskViewProfile.displayName }
    OfficeTaskbarPolicy = @{ id = $officePolicy.id; name = $officePolicy.displayName }
    OfficeOsFilter = @{ id = $officeFilter.id; name = $officeFilter.displayName }
    ProductionAssignment = 'NONE - explicit approval required'
    DeployedUtc = [DateTime]::UtcNow.ToString('o')
}
$result | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $PSScriptRoot 'deployed-objects.json') -Encoding UTF8
$result
