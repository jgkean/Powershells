#Requires -Version 5.1
<#
.SYNOPSIS
    Keeps Windows device names in sync with their Intune-assigned primary user (server-side, via Graph).

.DESCRIPTION
    Complements DeviceRename-PlatformScript\deviceRename.ps1 (which runs locally on the device at
    enrollment time and names it after the Entra join user). That local script has no way to see
    later primary-user changes, because "Intune primary user" has no local/registry artifact on the
    device itself. This script closes that gap by running from an admin workstation/harness with
    Graph access and reconciling device names against the CURRENT primary user on a schedule or on
    demand.

    Rules:
      - Devices with NO primary user assigned (blank) are treated as intentionally shared/lab/loaner
        devices and are SKIPPED - never renamed based on absence of a primary user.
      - Devices already assigned to the YourOrg_LabLoanerMachines / YourOrg_EnterpriseLoanerMachines Entra
        groups are always skipped, same exclusion as the local platform script's assignment scope.
      - ACF computers are always skipped: any device whose name contains an ACF token
        (ORGX-BOS-ACF-01, ORGX-ACF-LAP-02, ...) or whose primary user is contractor@.
      - Named exceptions are always skipped (configure `$excludedDeviceNames` in the script).
      - Primary users whose mailbox local-part is lab, lab2, lab3, lab4, and so on are always skipped.
      - The primary user comes from the assigned-user relationship (/managedDevices/{id}/users),
        which is what the device blade shows. On this tenant it currently matches the summary
        userPrincipalName field for every Windows device.
      - Devices whose last check-in is missing or older than 45 days are skipped.
      - Hybrid Entra-joined devices are skipped and logged - Microsoft Graph's setDeviceName action
        does not support hybrid-joined Windows devices (cloud-native/Azure AD joined only).
      - For devices named ORGX-<user>-<model...> (model may itself contain hyphens, e.g. X9-14), the
        existing model segment is preserved verbatim and only the <user> segment is recomputed from
        the current primary user. This avoids needing a "friendly model name" from Graph, which does
        not exist there (Graph only exposes the raw hardware model/MTM code, e.g. '20U90030US').
      - For devices that don't fit that pattern at all (legacy names, DESKTOP-xxxx, no-prefix names)
        but DO have a primary user, the fallback model token is the literal 'PC': ORGX-<user>-PC.
      - Devices whose name already matches the computed target are left untouched (no-op).

    Rename is issued via POST /beta/deviceManagement/managedDevices/{id}/setDeviceName, which is the
    Microsoft-documented remote rename action. Per Microsoft's docs this applies at the device's next
    natural restart via the Accounts CSP - it does NOT force an immediate reboot, matching the same
    deferred-apply behavior as the local script's `Rename-Computer -Force`.

    Requires delegated/app permission: DeviceManagementManagedDevices.PrivilegedOperations.All
    (already granted to the app registration used by Ensure-M365Admin.ps1 in this tenant).

.PARAMETER WhatIf
    Preview all changes without calling setDeviceName or modifying anything. Default behavior - you
    must pass -Apply to actually rename devices.

.PARAMETER Apply
    Actually perform the renames. Without this switch the script always runs as a dry run.

.PARAMETER IncludeLegacyNames
    Also rename devices that don't fit the ORGX-<user>-<model> pattern (DESKTOP-xxxx, no-prefix
    legacy names, etc.) using the ORGX-<user>-PC fallback, as long as they have a primary user.

.EXAMPLE
    .\Sync-DeviceRenamePrimaryUser.ps1
    Dry run - shows exactly what would change, changes nothing.

.EXAMPLE
    .\Sync-DeviceRenamePrimaryUser.ps1 -IncludeLegacyNames -Apply
    Applies renames for both drifted ORGX-pattern names and legacy non-conforming names.
#>
[CmdletBinding()]
param(
    [switch]$Apply,
    [switch]$IncludeLegacyNames,
    [string]$M365AuthScriptPath = (Join-Path $PSScriptRoot '..\Ensure-M365Admin.ps1')
)


$OrgName = 'YourOrg'
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

######### Settings (kept in sync with DeviceRename-PlatformScript\deviceRename.ps1) #########
$namePrefix = 'ORGX'
$maxNetBiosLength = 15
$legacyModelFallback = 'PC'
$exclusionGroupNames = @('YourOrg_LabLoanerMachines', 'YourOrg_EnterpriseLoanerMachines')
$excludedNameToken = 'ACF'
$excludedPrimaryUser = 'acf'
$excludedDeviceNames = @(
    'Example-LabPC',
    'ORGX-TESTDESK-PC',
    'ORGX-BSL-SPARE1',
    'EXAMPLE-LAPTOP-01',
    'EXAMPLE-LAPTOP-02',
    'EXAMPLE-LAPTOP-03'
)
# lab, lab2, lab3, lab4, ... (not labels like labloaner)
$excludedLabUserPattern = '^(?i)lab\d*$'
$staleCheckInDays = 45
###############################################################################################

if (-not (Test-Path -LiteralPath $M365AuthScriptPath)) {
    throw "M365 authentication helper not found: $M365AuthScriptPath"
}
. $M365AuthScriptPath

function Get-AllPages {
    param([Parameter(Mandatory)][string]$Uri, [hashtable]$Headers)
    $results = @()
    $next = $Uri
    while ($next) {
        $r = if ($Headers) { Invoke-MgGraphRequest -Method GET -Uri $next -Headers $Headers -ErrorAction Stop }
             else { Invoke-MgGraphRequest -Method GET -Uri $next -ErrorAction Stop }
        if ($r -and $r.ContainsKey('value')) { $results += @($r['value']) }
        $next = $r['@odata.nextLink']
    }
    return $results
}

function Get-AssignedPrimaryUserMap {
    param([Parameter(Mandatory)][string[]]$DeviceIds)
    $map = @{}
    for ($i = 0; $i -lt $DeviceIds.Count; $i += 20) {
        $end = [Math]::Min($i + 19, $DeviceIds.Count - 1)
        $chunk = @($DeviceIds[$i..$end])
        $requests = @()
        for ($n = 0; $n -lt $chunk.Count; $n++) {
            $requests += @{
                id = [string]($n + 1)
                method = 'GET'
                url = "/deviceManagement/managedDevices/$($chunk[$n])/users?`$select=userPrincipalName"
            }
        }
        $body = @{ requests = $requests } | ConvertTo-Json -Depth 6
        $resp = Invoke-MgGraphRequest -Method POST -Uri 'https://graph.microsoft.com/beta/$batch' -Body $body -ContentType 'application/json'
        foreach ($item in @($resp['responses'])) {
            $devId = $chunk[[int]$item['id'] - 1]
            if ([int]$item['status'] -ge 400) {
                $map[$devId] = 'ERROR'
                continue
            }
            $upns = @(@($item['body']['value']) | ForEach-Object { [string]$_['userPrincipalName'] } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            if ($upns.Count -gt 1) { $map[$devId] = 'MULTI:' + ($upns -join '|') }
            elseif ($upns.Count -eq 1) { $map[$devId] = [string]$upns[0] }
            else { $map[$devId] = '' }
        }
    }
    return $map
}

function Get-SanitizedNameToken {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Value, [int]$MaxLength = 15)
    $clean = ($Value.ToUpperInvariant() -replace '[^A-Z0-9-]', '')
    $clean = $clean -replace '-{2,}', '-'
    $clean = $clean.Trim('-')
    if ($MaxLength -gt 0 -and $clean.Length -gt $MaxLength) {
        $clean = $clean.Substring(0, $MaxLength).TrimEnd('-')
    }
    return $clean
}

function Get-TargetDeviceName {
    param(
        [Parameter(Mandatory)][string]$UserEmail,
        [Parameter(Mandatory)][string]$Prefix,
        [Parameter(Mandatory)][AllowEmptyString()][string]$ModelToken
    )
    $userPart = ($UserEmail -split '@')[0]
    $userToken = Get-SanitizedNameToken -Value $userPart -MaxLength $maxNetBiosLength
    if (-not $userToken) { throw "Username '$userPart' sanitized to empty." }

    $prefixToken = Get-SanitizedNameToken -Value $Prefix -MaxLength $maxNetBiosLength
    $modelToken = Get-SanitizedNameToken -Value $ModelToken -MaxLength $maxNetBiosLength

    if ($prefixToken -and $modelToken) {
        $fixedLen = $prefixToken.Length + $modelToken.Length + 2
        $userMax = $maxNetBiosLength - $fixedLen
        if ($userMax -lt 1) {
            # model segment alone is too long to fit alongside any user token - drop it
            $modelToken = ''
            $userMax = $maxNetBiosLength - $prefixToken.Length - 1
        }
        if ($userToken.Length -gt $userMax) {
            $userToken = $userToken.Substring(0, [Math]::Max(1, $userMax)).TrimEnd('-')
        }
        if ($modelToken) { return ('{0}-{1}-{2}' -f $prefixToken, $userToken, $modelToken) }
        return ('{0}-{1}' -f $prefixToken, $userToken)
    }

    $userMax = $maxNetBiosLength - $prefixToken.Length - 1
    if ($userToken.Length -gt $userMax) {
        $userToken = $userToken.Substring(0, [Math]::Max(1, $userMax)).TrimEnd('-')
    }
    return ('{0}-{1}' -f $prefixToken, $userToken)
}

function Test-ValidNetBiosName {
    param([string]$Name)
    return ($Name.Length -ge 1 -and $Name.Length -le 15 -and $Name -match '^[A-Z0-9]([A-Z0-9-]{0,13}[A-Z0-9])?$')
}

# --- Load exclusion group membership (Entra object IDs of devices) ---
Write-Host 'Loading lab/loaner exclusion group membership...' -ForegroundColor Cyan
$excludedDeviceAadIds = New-Object System.Collections.Generic.HashSet[string]
foreach ($grpName in $exclusionGroupNames) {
    try {
        $groups = @(Get-AllPages -Uri ("https://graph.microsoft.com/v1.0/groups?`$filter=displayName eq '" + $grpName + "'&`$select=id,displayName") -Headers @{ ConsistencyLevel = 'eventual' })
        if ($groups.Count -eq 0) {
            Write-Host ("  ! group not found: {0}" -f $grpName) -ForegroundColor DarkYellow
            continue
        }
        $gid = $groups[0]['id']
        # Cast to device so we get the member's deviceId (azureADDeviceId), not its Entra object id.
        $members = @(Get-AllPages -Uri ("https://graph.microsoft.com/v1.0/groups/" + $gid + "/members/microsoft.graph.device?`$select=id,deviceId"))
        foreach ($m in $members) { if ($m['deviceId']) { [void]$excludedDeviceAadIds.Add([string]$m['deviceId']) } }
        Write-Host ("  {0}: {1} members loaded" -f $grpName, $members.Count) -ForegroundColor DarkGray
    } catch {
        Write-Host ("  ! could not load group '{0}': {1}" -f $grpName, $_.Exception.Message) -ForegroundColor DarkYellow
    }
}

# --- Load Entra device trustType to detect/skip hybrid-joined devices ---
Write-Host 'Loading Entra device trust types (to skip hybrid-joined devices)...' -ForegroundColor Cyan
$trustTypeByDeviceId = @{}
try {
    $entraDevices = @(Get-AllPages -Uri "https://graph.microsoft.com/v1.0/devices?`$select=deviceId,trustType")
    foreach ($ed in $entraDevices) { $trustTypeByDeviceId[[string]$ed['deviceId']] = [string]$ed['trustType'] }
    Write-Host ("  Loaded trustType for {0} Entra devices" -f $trustTypeByDeviceId.Count) -ForegroundColor DarkGray
} catch {
    Write-Host ("  ! could not load Entra devices/trustType: {0}" -f $_.Exception.Message) -ForegroundColor DarkYellow
}

# --- Pull managed Windows devices ---
Write-Host 'Pulling Windows managed devices...' -ForegroundColor Cyan
$devices = @(Get-AllPages -Uri "https://graph.microsoft.com/v1.0/deviceManagement/managedDevices?`$filter=operatingSystem eq 'Windows'&`$select=id,deviceName,userPrincipalName,userId,azureADDeviceId,lastSyncDateTime")
Write-Host ("Total Windows managed devices: {0}" -f $devices.Count) -ForegroundColor Cyan
Write-Host 'Loading assigned primary users...' -ForegroundColor Cyan
$assignedUserById = Get-AssignedPrimaryUserMap -DeviceIds @($devices | ForEach-Object { [string]$_['id'] })
$staleCutoff = (Get-Date).ToUniversalTime().AddDays(-1 * $staleCheckInDays)

$namePattern = '^(?i)' + [regex]::Escape($namePrefix) + '-([A-Z0-9]+)-(.+)$'

$plan = @()
$excludedDeviceNameSet = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
foreach ($n in $excludedDeviceNames) { [void]$excludedDeviceNameSet.Add($n) }

$skippedBlank = 0; $skippedExcludedGroup = 0; $skippedHybrid = 0; $skippedLegacyNotIncluded = 0; $skippedAcf = 0; $skippedException = 0; $skippedStale = 0; $skippedUserLookup = 0
$noop = 0; $errors = 0

foreach ($d in $devices) {
    $id = [string]$d['id']
    $currentName = [string]$d['deviceName']
    $aadId = [string]$d['azureADDeviceId']
    $assignedUser = ''
    if ($assignedUserById.ContainsKey($id)) { $assignedUser = [string]$assignedUserById[$id] }
    else { $assignedUser = 'ERROR' }
    $upn = ''
    if ($assignedUser -eq 'ERROR' -or $assignedUser.StartsWith('MULTI:')) {
        $skippedUserLookup++
        $plan += [pscustomobject]@{ Id = $id; CurrentName = $currentName; TargetName = $null; UPN = $assignedUser; Action = 'SKIP (primary user lookup)' }
        continue
    }
    $upn = $assignedUser

    if ($aadId -and $excludedDeviceAadIds.Contains($aadId)) { $skippedExcludedGroup++; continue }

    $upnLocal = ''
    if (-not [string]::IsNullOrWhiteSpace($upn)) { $upnLocal = ($upn -split '@')[0] }
    $nameHasAcfToken = $currentName -match ('(?i)(^|-)' + [regex]::Escape($excludedNameToken) + '(-|$)')
    if ($nameHasAcfToken -or ($upnLocal -ieq $excludedPrimaryUser)) {
        $skippedAcf++
        $plan += [pscustomobject]@{ Id = $id; CurrentName = $currentName; TargetName = $null; UPN = $upn; Action = 'SKIP (ACF excluded)' }
        continue
    }

    $namedException = $excludedDeviceNameSet.Contains($currentName)
    $labAccount = ($upnLocal -match $excludedLabUserPattern)
    if ($namedException -or $labAccount) {
        $skippedException++
        $why = if ($namedException -and $labAccount) { 'named device + lab account' }
               elseif ($namedException) { 'named device' }
               else { 'lab account' }
        $plan += [pscustomobject]@{ Id = $id; CurrentName = $currentName; TargetName = $null; UPN = $upn; Action = ('SKIP (exception: ' + $why + ')') }
        continue
    }

    if ([string]::IsNullOrWhiteSpace($upn)) { $skippedBlank++; continue }

    $lastSync = $null
    $isStale = $true
    if ($d['lastSyncDateTime']) {
        try {
            $lastSync = [datetime]::Parse([string]$d['lastSyncDateTime']).ToUniversalTime()
            $isStale = $lastSync -lt $staleCutoff
        } catch {
            $isStale = $true
        }
    }
    if ($isStale) {
        $skippedStale++
        $seen = if ($lastSync) { $lastSync.ToString('yyyy-MM-dd') } else { 'none' }
        $plan += [pscustomobject]@{ Id = $id; CurrentName = $currentName; TargetName = $null; UPN = $upn; Action = ('SKIP (no check-in for ' + $staleCheckInDays + '+ days, last=' + $seen + ')') }
        continue
    }

    if ($aadId -and $trustTypeByDeviceId.ContainsKey($aadId)) {
        $tt = $trustTypeByDeviceId[$aadId]
        if ($tt -and $tt -ne 'AzureAd') {
            $skippedHybrid++
            $plan += [pscustomobject]@{ Id = $id; CurrentName = $currentName; TargetName = $null; UPN = $upn; Action = "SKIP (trustType=$tt, rename unsupported)" }
            continue
        }
    }

    $modelRegion = $null
    if ($currentName -match $namePattern) {
        $modelRegion = $Matches[2]
    } elseif ($IncludeLegacyNames) {
        $modelRegion = $legacyModelFallback
    } else {
        $skippedLegacyNotIncluded++
        continue
    }

    try {
        $targetName = Get-TargetDeviceName -UserEmail $upn -Prefix $namePrefix -ModelToken $modelRegion
    } catch {
        $errors++
        $plan += [pscustomobject]@{ Id = $id; CurrentName = $currentName; TargetName = $null; UPN = $upn; Action = ("ERROR: " + $_.Exception.Message) }
        continue
    }

    if (-not (Test-ValidNetBiosName -Name $targetName)) {
        $errors++
        $plan += [pscustomobject]@{ Id = $id; CurrentName = $currentName; TargetName = $targetName; UPN = $upn; Action = 'ERROR: computed name failed NetBIOS validation' }
        continue
    }

    if ($currentName -ieq $targetName) { $noop++; continue }

    $plan += [pscustomobject]@{ Id = $id; CurrentName = $currentName; TargetName = $targetName; UPN = $upn; Action = 'RENAME' }
}

$renameRows = @($plan | Where-Object { $_.Action -eq 'RENAME' })
$acfRows = @($plan | Where-Object { $_.Action -eq 'SKIP (ACF excluded)' })
$exceptionRows = @($plan | Where-Object { $_.Action -like 'SKIP (exception:*' })
$staleRows = @($plan | Where-Object { $_.Action -like 'SKIP (no check-in*' })
$userLookupRows = @($plan | Where-Object { $_.Action -eq 'SKIP (primary user lookup)' })
$skipRows = @($plan | Where-Object { $_.Action -like 'SKIP (trustType*' })
$errorRows = @($plan | Where-Object { $_.Action -like 'ERROR*' })

Write-Host "`n=== Summary ===" -ForegroundColor Green
Write-Host ("Already correct (no-op):            {0}" -f $noop)
Write-Host ("Blank primary user (skipped):        {0}" -f $skippedBlank)
Write-Host ("Lab/loaner group (skipped):          {0}" -f $skippedExcludedGroup)
Write-Host ("ACF computers (skipped):             {0}" -f $skippedAcf)
Write-Host ("Named/lab-account exceptions:        {0}" -f $skippedException)
Write-Host ("No check-in for 45+ days (skipped):  {0}" -f $skippedStale)
Write-Host ("Primary user lookup issues:          {0}" -f $skippedUserLookup)
Write-Host ("Hybrid-joined (skipped, see list):   {0}" -f $skipRows.Count)
Write-Host ("Legacy name not included (skipped):  {0}" -f $skippedLegacyNotIncluded)
Write-Host ("Errors:                               {0}" -f $errorRows.Count)
Write-Host ("TO RENAME:                            {0}" -f $renameRows.Count)

if ($renameRows.Count -gt 0) {
    Write-Host "`n--- Planned renames ---" -ForegroundColor Yellow
    $renameRows | Select-Object CurrentName, TargetName, UPN | Format-Table -AutoSize | Out-String | Write-Host
}
if ($acfRows.Count -gt 0) {
    Write-Host "`n--- Skipped (ACF) ---" -ForegroundColor Yellow
    $acfRows | Select-Object CurrentName, UPN | Format-Table -AutoSize | Out-String | Write-Host
}
if ($exceptionRows.Count -gt 0) {
    Write-Host "`n--- Skipped (named device or lab account) ---" -ForegroundColor Yellow
    $exceptionRows | Select-Object CurrentName, UPN, Action | Format-Table -AutoSize | Out-String | Write-Host
}
if ($staleRows.Count -gt 0) {
    Write-Host "`n--- Skipped (no check-in for 45+ days) ---" -ForegroundColor Yellow
    $staleRows | Select-Object CurrentName, UPN, Action | Format-Table -AutoSize | Out-String | Write-Host
}
if ($userLookupRows.Count -gt 0) {
    Write-Host "`n--- Skipped (primary user lookup) ---" -ForegroundColor Yellow
    $userLookupRows | Select-Object CurrentName, UPN, Action | Format-Table -AutoSize | Out-String | Write-Host
}
if ($skipRows.Count -gt 0) {
    Write-Host "`n--- Skipped (hybrid-joined) ---" -ForegroundColor Yellow
    $skipRows | Select-Object CurrentName, UPN, Action | Format-Table -AutoSize | Out-String | Write-Host
}
if ($errorRows.Count -gt 0) {
    Write-Host "`n--- Errors ---" -ForegroundColor Red
    $errorRows | Select-Object CurrentName, TargetName, UPN, Action | Format-Table -AutoSize | Out-String | Write-Host
}

if (-not $Apply) {
    Write-Host "`nDry run only - no changes made. Re-run with -Apply to execute the renames above." -ForegroundColor Cyan
    exit 0
}

if ($renameRows.Count -eq 0) {
    Write-Host "`nNothing to apply." -ForegroundColor Cyan
    exit 0
}

Write-Host "`nApplying renames via setDeviceName..." -ForegroundColor Cyan
$applied = 0; $failed = 0
foreach ($row in $renameRows) {
    try {
        $body = @{ deviceName = $row.TargetName } | ConvertTo-Json -Compress
        Invoke-MgGraphRequest -Method POST -Uri ("https://graph.microsoft.com/beta/deviceManagement/managedDevices/" + $row.Id + "/setDeviceName") -Body $body -ContentType 'application/json' -ErrorAction Stop | Out-Null
        Write-Host ("  OK: {0} -> {1}" -f $row.CurrentName, $row.TargetName) -ForegroundColor Green
        $applied++
    } catch {
        Write-Host ("  FAILED: {0} -> {1}: {2}" -f $row.CurrentName, $row.TargetName, $_.Exception.Message) -ForegroundColor Red
        $failed++
    }
}
Write-Host ("`nApplied: {0}  Failed: {1}" -f $applied, $failed) -ForegroundColor Cyan
Write-Host 'Rename applies at each device''s next natural restart (Accounts CSP) - no reboot was forced.' -ForegroundColor Cyan
