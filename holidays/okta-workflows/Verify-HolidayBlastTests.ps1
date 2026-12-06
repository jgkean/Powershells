#Requires -Version 5.1
<#
.SYNOPSIS
    Read-only Graph check of Org holiday events vs future CSV rows.

.DESCRIPTION
    Lists Org-Holiday / Holiday calendar events for one user, compares them to
    org-holidays-sample-2026.csv rows on or after -OnOrAfter, and prints present vs
    missing plus showAs and transactionId.

    GET only. Never deletes, never POSTs, never PATCHes calendar events.

.PARAMETER User
    UPN or Graph user id (for example user.test@example.com).

.PARAMETER HolidayCsv
    Canonical holiday table export.

.PARAMETER OnOrAfter
    Future-row cutoff (yyyy-MM-dd). Default 2026-09-15.

.PARAMETER ViewStart
    calendarView start (yyyy-MM-dd). Default 2026-10-01.

.PARAMETER ViewEnd
    calendarView end exclusive-ish (yyyy-MM-dd). Default 2027-01-10.

.PARAMETER SaveJson
    Optional path to write a snapshot of the comparison.

.EXAMPLE
    .\Verify-HolidayBlastTests.ps1 -User user.test@example.com

.EXAMPLE
    .\Verify-HolidayBlastTests.ps1 -User 00000000-0000-0000-0000-000000000010
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$User,

    [string]$HolidayCsv = (Join-Path $PSScriptRoot '..\org-holidays-sample-2026-7.csv'),

    [string]$OnOrAfter = '2026-09-15',

    [string]$ViewStart = '2026-10-01',

    [string]$ViewEnd = '2027-01-10',

    [string]$SaveJson
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-Prop {
    param($Object, [string]$Name)
    if ($null -eq $Object) { return $null }
    if ($Object -is [hashtable] -or $Object -is [System.Collections.IDictionary]) {
        if ($Object.Contains($Name)) { return $Object[$Name] }
        return $null
    }
    $prop = $Object.PSObject.Properties[$Name]
    if ($prop) { return $prop.Value }
    return $null
}

function Test-Blank {
    param($Value)
    return [string]::IsNullOrWhiteSpace([string]$Value)
}

function ConvertTo-Flag {
    param($Value)
    if ($Value -is [bool]) { return [bool]$Value }
    $t = ([string]$Value).Trim()
    return ($t -eq 'true' -or $t -eq 'True' -or $t -eq 'TRUE' -or $t -eq '1')
}

function Get-EventDate {
    param($Event)
    $start = Get-Prop $Event 'start'
    if ($null -eq $start) { return '' }
    $dt = [string](Get-Prop $start 'dateTime')
    if (Test-Blank $dt) { $dt = [string](Get-Prop $start 'date') }
    if (Test-Blank $dt) { return '' }
    if ($dt.Length -ge 10) { return $dt.Substring(0, 10) }
    return $dt
}

function Test-HolidayEvent {
    param($Event)
    $subject = [string](Get-Prop $Event 'subject')
    $tid = [string](Get-Prop $Event 'transactionId')
    if (-not (Test-Blank $tid) -and $tid -like 'Org-Holiday-*') { return $true }
    if ($subject -like 'Holiday:*' -or $subject -like 'Holiday -*' -or $subject -like '*Org-Holiday*') { return $true }
    if ($subject -match '(?i)holiday|year-end closure|thanksgiving|indigenous') { return $true }
    return $false
}

function Get-ExpectedShowAs {
    param(
        [Parameter(Mandatory)][string]$HomeCity,
        [Parameter(Mandatory)][bool]$Boston,
        [Parameter(Mandatory)][bool]$Basel
    )
    $home = $HomeCity.Trim()
    if ($home -eq 'Boston') {
        if ($Boston) { return 'oof' }
        if ($Basel) { return 'free' }
        return $null
    }
    if ($home -eq 'Basel') {
        if ($Basel) { return 'oof' }
        if ($Boston) { return 'free' }
        return $null
    }
    return $null
}

function Get-ExpectedName {
    param(
        [Parameter(Mandatory)][string]$HomeCity,
        [Parameter(Mandatory)][bool]$Boston,
        [Parameter(Mandatory)][bool]$Basel,
        [string]$NameBoston,
        [string]$NameBasel
    )
    $home = $HomeCity.Trim()
    if ($home -eq 'Boston') {
        if ($Boston) { return $NameBoston }
        if ($Basel) { return $NameBasel }
        return ''
    }
    if ($home -eq 'Basel') {
        if ($Basel) { return $NameBasel }
        if ($Boston) { return $NameBoston }
        return ''
    }
    return ''
}

function Invoke-GraphGet {
    param([Parameter(Mandatory)][string]$Uri)
    return Invoke-MgGraphRequest -Method GET -Uri $Uri
}

function Get-GraphAll {
    param([Parameter(Mandatory)][string]$Uri)
    $items = New-Object 'System.Collections.Generic.List[object]'
    do {
        $page = Invoke-GraphGet -Uri $Uri
        foreach ($v in @(Get-Prop $page 'value')) {
            if ($null -ne $v) { [void]$items.Add($v) }
        }
        $Uri = [string](Get-Prop $page '@odata.nextLink')
    } while (-not (Test-Blank $Uri))
    return $items
}

if (-not (Test-Path -LiteralPath $HolidayCsv)) {
    throw "Holiday CSV not found: $HolidayCsv"
}

$ensure = Join-Path $HOME 'Desktop\Powershell\Ensure-M365Admin.ps1'
if (-not (Test-Path -LiteralPath $ensure)) {
    throw "Ensure-M365Admin.ps1 not found: $ensure"
}

Write-Host 'READ ONLY. No calendar writes.' -ForegroundColor Green
$auth = & $ensure -PassThru
$authMode = 'unknown'
if ($auth) { $authMode = [string](Get-Prop $auth 'AuthMode') }
Write-Host ("AuthMode={0}" -f $authMode)

$selectUser = 'id,displayName,userPrincipalName,mail,city,onPremisesExtensionAttributes'
$userUri = 'https://graph.microsoft.com/v1.0/users/{0}?$select={1}' -f [uri]::EscapeDataString($User), $selectUser
$graphUser = Invoke-GraphGet -Uri $userUri
$userId = [string](Get-Prop $graphUser 'id')
$upn = [string](Get-Prop $graphUser 'userPrincipalName')
$display = [string](Get-Prop $graphUser 'displayName')
$city = [string](Get-Prop $graphUser 'city')
$ext = Get-Prop $graphUser 'onPremisesExtensionAttributes'
$attr3 = [string](Get-Prop $ext 'extensionAttribute3')
$homeCity = $city.Trim()

Write-Host ''
Write-Host ("=== {0} <{1}> ===" -f $display, $upn) -ForegroundColor Cyan
Write-Host ("Graph id     : {0}" -f $userId)
Write-Host ("city / home  : {0}" -f $city)
Write-Host ("attr3        : {0}" -f $attr3)

$viewUri = 'https://graph.microsoft.com/v1.0/users/{0}/calendarView?startDateTime={1}T00:00:00Z&endDateTime={2}T00:00:00Z&$top=50&$select=id,subject,showAs,isAllDay,isCancelled,start,end,transactionId,iCalUId,type' -f $userId, $ViewStart, $ViewEnd

$events = $null
$calendarReadable = $true
$calendarError = ''
try {
    $events = @(Get-GraphAll -Uri $viewUri)
}
catch {
    $calendarReadable = $false
    $calendarError = $_.Exception.Message
}

if (-not $calendarReadable) {
    Write-Host ''
    Write-Host 'calendarView NOT readable. Stopping without writes or escalation.' -ForegroundColor Yellow
    Write-Host $calendarError
    if ($authMode -eq 'Delegated') {
        Write-Host 'Delegated Graph often has no Calendars scopes (403). App-only with mailbox access is the usual path.'
    }
    if ($SaveJson) {
        $fail = [ordered]@{
            capturedAt       = (Get-Date).ToString('o')
            authMode         = $authMode
            userId           = $userId
            upn              = $upn
            city             = $city
            attr3            = $attr3
            calendarReadable = $false
            error            = $calendarError
        }
        $dir = Split-Path -Parent $SaveJson
        if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
        ($fail | ConvertTo-Json -Depth 6) | Set-Content -LiteralPath $SaveJson -Encoding UTF8
        Write-Host ("Wrote {0}" -f $SaveJson)
    }
    return
}

$holidayHits = @($events | Where-Object { Test-HolidayEvent $_ })
Write-Host ''
Write-Host ("calendarView window {0} .. {1}" -f $ViewStart, $ViewEnd)
Write-Host ("All events in view : {0}" -f $events.Count)
Write-Host ("Holiday-like hits  : {0}" -f $holidayHits.Count)

Write-Host ''
Write-Host '=== Existing holiday-like events ===' -ForegroundColor Cyan
if ($holidayHits.Count -eq 0) {
    Write-Host '  (none)'
}
else {
    $holidayHits |
        Sort-Object { Get-EventDate $_ }, { [string](Get-Prop $_ 'subject') } |
        ForEach-Object {
            $tid = [string](Get-Prop $_ 'transactionId')
            if (Test-Blank $tid) { $tid = '(not returned)' }
            '{0}  showAs={1,-6}  allDay={2}  tid={3}  {4}' -f `
                (Get-EventDate $_),
                ([string](Get-Prop $_ 'showAs')),
                ([string](Get-Prop $_ 'isAllDay')),
                $tid,
                ([string](Get-Prop $_ 'subject'))
        }
}

$rows = Import-Csv -LiteralPath $HolidayCsv
$future = @($rows | Where-Object { [string]$_.date -ge $OnOrAfter })
$compare = New-Object 'System.Collections.Generic.List[object]'
$missing = 0
$present = 0
$dupes = 0
$showMismatch = 0

Write-Host ''
Write-Host ("=== CSV future rows (date >= {0}) vs calendar ===" -f $OnOrAfter) -ForegroundColor Cyan

foreach ($row in $future) {
    $date = [string]$row.date
    $boston = ConvertTo-Flag $row.boston
    $basel = ConvertTo-Flag $row.basel
    $expectedShow = Get-ExpectedShowAs -HomeCity $homeCity -Boston $boston -Basel $basel
    $expectedName = Get-ExpectedName -HomeCity $homeCity -Boston $boston -Basel $basel -NameBoston $row.name_boston -NameBasel $row.name_basel
    $clientId = [string]$row.client_id

    if ($null -eq $expectedShow) {
        $compare.Add([pscustomobject]@{
                Date          = $date
                Status        = 'SKIP'
                ClientId      = $clientId
                ExpectedShow  = ''
                ActualShow    = ''
                TransactionId = ''
                Subject       = ''
                MatchCount    = 0
                Note          = 'neither home nor other-site flag applies'
            }) | Out-Null
        continue
    }

    $matches = @($holidayHits | Where-Object {
            $tid = [string](Get-Prop $_ 'transactionId')
            $subj = [string](Get-Prop $_ 'subject')
            $ed = Get-EventDate $_
            if (-not (Test-Blank $tid) -and $tid -eq $clientId) { return $true }
            if ($ed -ne $date) { return $false }
            if ($subj -like ('*{0}*' -f $expectedName) -and -not (Test-Blank $expectedName)) { return $true }
            if ($subj -like 'Holiday:*' -or $subj -like 'Holiday -*') { return $true }
            return $false
        })

    $status = if ($matches.Count -eq 0) { 'MISSING' } elseif ($matches.Count -eq 1) { 'PRESENT' } else { 'DUPLICATE' }
    if ($status -eq 'MISSING') { $missing++ }
    elseif ($status -eq 'PRESENT') { $present++ }
    else { $dupes++; $present++ }

    $actualShow = ''
    $actualTid = ''
    $actualSubj = ''
    $note = ''
    if ($matches.Count -gt 0) {
        $first = $matches[0]
        $actualShow = [string](Get-Prop $first 'showAs')
        $actualTid = [string](Get-Prop $first 'transactionId')
        $actualSubj = [string](Get-Prop $first 'subject')
        if (Test-Blank $actualTid) { $actualTid = '(not returned)' }
        if ($actualShow -and $actualShow -ne $expectedShow) {
            $showMismatch++
            $note = "showAs is $actualShow; rule wants $expectedShow (older busy stamps are expected until a new id is used)"
        }
        if ($matches.Count -gt 1) {
            $note = ('{0} events on this date' -f $matches.Count)
        }
    }

    $compare.Add([pscustomobject]@{
            Date          = $date
            Status        = $status
            ClientId      = $clientId
            ExpectedShow  = $expectedShow
            ActualShow    = $actualShow
            TransactionId = $actualTid
            Subject       = $actualSubj
            MatchCount    = $matches.Count
            Note          = $note
            ExpectedName  = $expectedName
            Boston        = $boston
            Basel         = $basel
        }) | Out-Null
}

$compare | ForEach-Object {
    $line = '{0}  {1,-9}  want={2,-4}  got={3,-6}  tid={4}  {5}' -f `
        $_.Date, $_.Status, $_.ExpectedShow, $_.ActualShow, $_.TransactionId, $_.Subject
    if ($_.Note) { $line = "$line  ({0})" -f $_.Note }
    Write-Host $line
}

$matchedDates = @{}
foreach ($row in $compare) {
    if ($row.Status -eq 'PRESENT' -or $row.Status -eq 'DUPLICATE') {
        $matchedDates[$row.Date] = $true
    }
}
$extras = @($holidayHits | Where-Object {
        $ed = Get-EventDate $_
        -not $matchedDates.ContainsKey($ed)
    })

Write-Host ''
Write-Host '=== Summary ===' -ForegroundColor Cyan
Write-Host ("Future CSV rows     : {0}" -f $future.Count)
Write-Host ("Present             : {0}" -f $present)
Write-Host ("Missing             : {0}" -f $missing)
Write-Host ("Duplicate dates     : {0}" -f $dupes)
Write-Host ("showAs vs oof/free  : {0} differ (busy leftovers are OK for A/B idempotency tests)" -f $showMismatch)
Write-Host ("Unmatched holiday   : {0}" -f $extras.Count)
if ($extras.Count -gt 0) {
    $extras | ForEach-Object {
        '  extra {0}  {1}  {2}' -f (Get-EventDate $_), (Get-Prop $_ 'showAs'), (Get-Prop $_ 'subject')
    }
}

$tg = @($compare | Where-Object { $_.ClientId -eq 'Org-Holiday-2026-11-26' })
if ($tg.Count -gt 0) {
    Write-Host ''
    Write-Host '=== Flow A Thanksgiving anchor (2026-11-26) ===' -ForegroundColor Cyan
    $tg | ForEach-Object {
        Write-Host ("status={0} count={1} showAs={2} tid={3}" -f $_.Status, $_.MatchCount, $_.ActualShow, $_.TransactionId)
        if ($_.Status -eq 'PRESENT' -and $_.MatchCount -eq 1) {
            Write-Host 'Baseline has exactly one Thanksgiving event. Flow A rerun should 400 or return the same event; count must stay 1.'
        }
        elseif ($_.Status -eq 'MISSING') {
            Write-Host 'Thanksgiving is missing. Flow A test is no longer an idempotency check on an existing row.'
        }
        else {
            Write-Host 'Thanksgiving is not a clean single event. Do not treat Flow A as a no-junk-duplicate test until this is a count of 1.'
        }
    }
}

Write-Host ''
Write-Host 'No calendar events were created, updated, or deleted.' -ForegroundColor Green

if ($SaveJson) {
    $snap = [ordered]@{
        capturedAt       = (Get-Date).ToString('o')
        authMode         = $authMode
        userId           = $userId
        upn              = $upn
        displayName      = $display
        city             = $city
        attr3            = $attr3
        calendarReadable = $true
        viewStart        = $ViewStart
        viewEnd          = $ViewEnd
        onOrAfter        = $OnOrAfter
        allEventsInView  = $events.Count
        holidayHits      = $holidayHits.Count
        present          = $present
        missing          = $missing
        duplicateDates   = $dupes
        showAsMismatch   = $showMismatch
        extraHoliday     = $extras.Count
        rows             = @($compare)
        events           = @(
            $holidayHits | ForEach-Object {
                [ordered]@{
                    date          = Get-EventDate $_
                    subject       = [string](Get-Prop $_ 'subject')
                    showAs        = [string](Get-Prop $_ 'showAs')
                    isAllDay      = [string](Get-Prop $_ 'isAllDay')
                    transactionId = [string](Get-Prop $_ 'transactionId')
                    id            = [string](Get-Prop $_ 'id')
                }
            }
        )
    }
    $dir = Split-Path -Parent $SaveJson
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }
    ($snap | ConvertTo-Json -Depth 8) | Set-Content -LiteralPath $SaveJson -Encoding UTF8
    Write-Host ("Wrote {0}" -f $SaveJson)
}
