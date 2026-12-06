#Requires -RunAsAdministrator
#Requires -Version 5.1
<#
.SYNOPSIS
    Collects local 7-Zip / Chocolatey / Intune Win32 diagnostics after a failed deploy.

.DESCRIPTION
    Run on the affected endpoint as Administrator. Produces a timestamped folder
    (and ZIP) with IME logs, Chocolatey install logs, choco package state,
    7-Zip file detection, detection-script dry-run output, and a summary.

.PARAMETER OutputRoot
    Parent folder for the diagnostic bundle. Default: Desktop.

.PARAMETER Zip
    Also create a .zip next to the output folder.

.PARAMETER ConsoleOnly
    Print key findings to the console only; do not write a bundle folder.

.PARAMETER TailLines
    Number of matching IME log lines to include in the filtered tail file.

.EXAMPLE
    .\Collect-7zipDiagnostics.ps1

.EXAMPLE
    .\Collect-7zipDiagnostics.ps1 -OutputRoot 'C:\Temp' -Zip

.EXAMPLE
    .\Collect-7zipDiagnostics.ps1 -ConsoleOnly
#>

[CmdletBinding()]
param(
    [string]$OutputRoot = [Environment]::GetFolderPath('Desktop'),
    [switch]$Zip,
    [switch]$ConsoleOnly,
    [int]$TailLines = 500,
    [string]$IntuneAppId = '91949321-7462-45a6-a16f-8b3d040602ce',
    [string]$ChocoAppId = '69db4f34-3106-4dfb-bdb8-56800ac6997e',
    [string[]]$ChocoPackageIds = @('7zip.install', '7zip')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Continue'

$DetectScript      = Join-Path $PSScriptRoot 'Detect-7zip.ps1'
$ChocoInstallLog   = Join-Path $env:TEMP 'ChocoApp-Intune-Install.log'
$ChocolateyLog     = Join-Path $env:TEMP 'Chocolatey-Intune-Install.log'
$ChocoExe          = Join-Path $env:ProgramData 'chocolatey\bin\choco.exe'
$ImeLogRoot        = "$env:ProgramData\Microsoft\IntuneManagementExtension\Logs"
$SevenZipPaths     = @(
    (Join-Path ${env:ProgramFiles} '7-Zip\7z.exe')
    (Join-Path ${env:ProgramFiles(x86)} '7-Zip\7z.exe')
)

$FilterPattern = '7-?Zip|7zip|91949321|69db4f34|ChocoApp|choco|Chocolatey|Install-ChocoApp|Detect-7zip|0x87D1041C|0x80070643|1618|60001|commitFile|Win32App|AgentExecutor'

function Write-Section {
    param([string]$Title)
    if (-not $script:ConsoleOnly) {
        Add-Content -Path $script:SummaryPath -Value "`n=== $Title ===`n"
    }
    Write-Host "`n=== $Title ===" -ForegroundColor Cyan
}

function Copy-IfExists {
    param(
        [string]$Source,
        [string]$DestDir,
        [string]$Label = ''
    )
    if (-not (Test-Path -LiteralPath $Source)) { return $false }
    $leaf = if ($Label) { $Label } else { Split-Path -Leaf $Source }
    Copy-Item -LiteralPath $Source -Destination (Join-Path $DestDir $leaf) -Force -ErrorAction SilentlyContinue
    return $true
}

function Export-Text {
    param(
        [string]$Path,
        [scriptblock]$Block
    )
    try {
        $output = & $Block | Out-String -Width 4096
        if (-not $script:ConsoleOnly) {
            Set-Content -Path $Path -Value $output -Encoding UTF8
            Add-Content -Path $script:SummaryPath -Value (Get-Content $Path -Raw)
        }
        Write-Host $output
    }
    catch {
        $msg = "ERROR: $($_.Exception.Message)"
        if (-not $script:ConsoleOnly) {
            Set-Content -Path $Path -Value $msg -Encoding UTF8
            Add-Content -Path $script:SummaryPath -Value "ERROR in $(Split-Path -Leaf $Path): $($_.Exception.Message)"
        }
        Write-Host $msg -ForegroundColor Red
    }
}

function Get-DetectScriptResult {
    param([string]$ScriptPath)

    if (-not (Test-Path -LiteralPath $ScriptPath)) {
        return @{
            ExitCode = $null
            StdOut   = "Detect script not found: $ScriptPath"
            StdErr   = ''
        }
    }

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe"
    $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$ScriptPath`""
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError  = $true
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    $stdout = $p.StandardOutput.ReadToEnd()
    $stderr = $p.StandardError.ReadToEnd()
    $p.WaitForExit()

    return @{
        ExitCode = $p.ExitCode
        StdOut   = $stdout
        StdErr   = $stderr
    }
}

function Get-ChocoState {
    if (-not (Test-Path -LiteralPath $ChocoExe)) {
        return @('Chocolatey CLI: NOT FOUND')
    }

    $lines = @(
        "Chocolatey CLI: $ChocoExe"
        "choco --version: $((& $ChocoExe --version 2>&1 | Select-Object -First 1).ToString().Trim())"
        ''
        '--- choco list (local, package ids) ---'
    )

    foreach ($packageId in $ChocoPackageIds) {
        $line = & $ChocoExe list --local-only $packageId --exact --limit-output --no-color 2>&1 |
            Select-Object -First 1
        $lines += if ($line) { $line.ToString() } else { "$packageId|(not installed)" }
    }

    return $lines
}

function Get-SevenZipState {
    $lines = @('--- 7z.exe on disk ---')
    $found = $false

    foreach ($path in $SevenZipPaths) {
        if (Test-Path -LiteralPath $path) {
            $found = $true
            $item = Get-Item -LiteralPath $path
            $lines += "Path         : $path"
            $lines += "FileVersion  : $($item.VersionInfo.FileVersion)"
            $lines += "ProductVersion: $($item.VersionInfo.ProductVersion)"
            $lines += "LastWriteTime: $($item.LastWriteTime)"
            $lines += ''
        }
    }

    if (-not $found) {
        $lines += '7z.exe not found under Program Files.'
    }

    return $lines
}

function Get-ImeTail {
    param([int]$Last)

    $blocks = @()
    Get-ChildItem $ImeLogRoot -Filter '*.log' -ErrorAction SilentlyContinue | ForEach-Object {
        $matches = Select-String -Path $_.FullName -Pattern $FilterPattern -ErrorAction SilentlyContinue |
            Select-Object -Last $Last
        if ($matches) {
            $blocks += "===== $($_.Name) (last $($matches.Count) matching lines) ====="
            $blocks += ($matches | ForEach-Object { $_.Line })
            $blocks += ''
        }
    }
    return ($blocks -join [Environment]::NewLine)
}

if ($ConsoleOnly) {
    Write-Section 'System'
    Export-Text -Path $null -Block {
        [PSCustomObject]@{
            ComputerName = $env:COMPUTERNAME
            UserName     = $env:USERNAME
            Collected    = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
            IntuneAppId  = $IntuneAppId
        } | Format-List *
    }

    Write-Section 'Chocolatey / 7-Zip state'
    Export-Text -Path $null -Block {
        Get-ChocoState
        ''
        Get-SevenZipState
    }

    Write-Section 'Package install logs'
    Export-Text -Path $null -Block {
        foreach ($logPath in @($ChocoInstallLog, $ChocolateyLog)) {
            "===== $(Split-Path -Leaf $logPath) ====="
            if (Test-Path -LiteralPath $logPath) {
                Get-Content -LiteralPath $logPath -Tail 80
            }
            else {
                "(not found)"
            }
            ''
        }
    }

    Write-Section 'Detect-7zip.ps1 dry-run'
    $detect = Get-DetectScriptResult -ScriptPath $DetectScript
    Export-Text -Path $null -Block {
        "ExitCode: $($detect.ExitCode) (0 + stdout = Installed, 0 + no stdout = Not installed)"
        '--- STDOUT ---'
        if ($detect.StdOut) { $detect.StdOut.TrimEnd() } else { '(empty)' }
        '--- STDERR ---'
        if ($detect.StdErr) { $detect.StdErr.TrimEnd() } else { '(empty)' }
    }

    Write-Section 'IME log tail (filtered)'
    Export-Text -Path $null -Block { Get-ImeTail -Last $TailLines }
    return
}

$Timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$HostLabel = $env:COMPUTERNAME
$OutDir    = Join-Path $OutputRoot "7zip-Intune-Diagnostics-$HostLabel-$Timestamp"
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
$SummaryPath = Join-Path $OutDir '00-SUMMARY.txt'

Set-Content -Path $SummaryPath -Value @(
    '7-Zip Intune Win32 diagnostic bundle'
    "Collected : $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
    "Computer  : $HostLabel"
    "User      : $env:USERNAME"
    "IntuneApp : $IntuneAppId"
    "ChocoApp  : $ChocoAppId"
    ''
) -Encoding UTF8

Write-Host "Collecting diagnostics to:`n  $OutDir" -ForegroundColor Green

Write-Section 'System'
Export-Text (Join-Path $OutDir '01-system.txt') {
    [PSCustomObject]@{
        ComputerName = $env:COMPUTERNAME
        UserName     = $env:USERNAME
        IsAdmin      = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        OS           = (Get-CimInstance Win32_OperatingSystem).Caption
        OSVersion    = (Get-CimInstance Win32_OperatingSystem).Version
        Build        = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').DisplayVersion
        Arch         = $env:PROCESSOR_ARCHITECTURE
        PowerShell   = $PSVersionTable.PSVersion.ToString()
    } | Format-List *
    ''
    '--- Pending reboot flags ---'
    $rebootKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
    if (Test-Path $rebootKey) { Get-ItemProperty $rebootKey } else { 'No WU reboot required key' }
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\IntuneManagementExtension\RebootSettings\RebootFlag') { 'IME reboot flag present' }
}

Write-Section 'Chocolatey / 7-Zip state'
Export-Text (Join-Path $OutDir '02-choco-7zip-state.txt') {
    Get-ChocoState
    ''
    Get-SevenZipState
    ''
    '--- ARP entries ---'
    foreach ($hive in @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )) {
        Get-ItemProperty $hive -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -match '7-?Zip|7zip' } |
            Select-Object PSChildName, DisplayName, DisplayVersion, Publisher, InstallDate, UninstallString |
            Format-List
    }
}

Write-Section 'Package install logs'
$logDir = Join-Path $OutDir '03-package-logs'
New-Item -ItemType Directory -Path $logDir -Force | Out-Null
foreach ($logPath in @($ChocoInstallLog, $ChocolateyLog)) {
    [void](Copy-IfExists -Source $logPath -DestDir $logDir)
}
Export-Text (Join-Path $OutDir '03-package-logs-tail.txt') {
    foreach ($logPath in @($ChocoInstallLog, $ChocolateyLog)) {
        "===== $(Split-Path -Leaf $logPath) ====="
        if (Test-Path -LiteralPath $logPath) {
            Get-Content -LiteralPath $logPath -Tail 120
        }
        else {
            "(not found: $logPath)"
        }
        ''
    }
}

Write-Section 'Detect-7zip.ps1 dry-run'
$detect = Get-DetectScriptResult -ScriptPath $DetectScript
$detectOut = Join-Path $OutDir '04-detect-script-output.txt'
@(
    "ExitCode: $($detect.ExitCode) (0 + stdout = Installed, 0 + no stdout = Not installed)"
    '--- STDOUT ---'
    $detect.StdOut
    '--- STDERR ---'
    $detect.StdErr
) | Set-Content -Path $detectOut -Encoding UTF8
Add-Content -Path $SummaryPath -Value (Get-Content $detectOut -Raw)

Write-Section 'Intune Management Extension logs'
$imeDir = Join-Path $OutDir '05-ime-logs'
New-Item -ItemType Directory -Path $imeDir -Force | Out-Null
foreach ($logName in @(
    'IntuneManagementExtension.log',
    'AppWorkload.log',
    'AgentExecutor.log',
    'ClientHealth.log',
    'AppActionProcessor.log'
)) {
    [void](Copy-IfExists -Source (Join-Path $ImeLogRoot $logName) -DestDir $imeDir)
}

$imeTail = Join-Path $OutDir '05-ime-tail-7zip.txt'
Get-ImeTail -Last $TailLines | Set-Content -Path $imeTail -Encoding UTF8
Add-Content -Path $SummaryPath -Value (Get-Content $imeTail -Raw)

Write-Section 'IMECache'
$imeCacheDir = Join-Path $OutDir '06-ime-cache'
New-Item -ItemType Directory -Path $imeCacheDir -Force | Out-Null
foreach ($root in @(
    "$env:WINDIR\IMECache\$IntuneAppId",
    "$env:WINDIR\IMECache\$ChocoAppId",
    "$env:WINDIR\IMECache"
)) {
    if (-not (Test-Path -LiteralPath $root)) { continue }

    $label = Split-Path -Leaf $root
    Export-Text (Join-Path $imeCacheDir "$label-listing.txt") {
        Get-ChildItem -LiteralPath $root -Recurse -ErrorAction SilentlyContinue |
            Select-Object FullName, Length, LastWriteTime |
            Sort-Object LastWriteTime -Descending |
            Select-Object -First 200
    }

    if ($root -like "*$IntuneAppId*" -or $root -like "*$ChocoAppId*") {
        Get-ChildItem -LiteralPath $root -Recurse -Include '*.log', '*.txt' -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending |
            Select-Object -First 20 |
            ForEach-Object { Copy-IfExists -Source $_.FullName -DestDir $imeCacheDir -Label $_.Name | Out-Null }
    }
}

Write-Section 'Processes'
Export-Text (Join-Path $OutDir '07-processes.txt') {
    Get-Process -Name 'IntuneManagementExtension', 'AgentExecutor', 'choco', '7zFM', '7zG' -ErrorAction SilentlyContinue |
        Select-Object Name, Id, StartTime, Path |
        Format-Table -AutoSize
}

Write-Section 'Network (Chocolatey community)'
Export-Text (Join-Path $OutDir '08-network-test.txt') {
    '--- DNS ---'
    try {
        Resolve-DnsName 'community.chocolatey.org' -ErrorAction Stop | Select-Object -First 3
    }
    catch {
        $_.Exception.Message
    }
    ''
    '--- TCP 443 test ---'
    try {
        $r = Test-NetConnection -ComputerName 'community.chocolatey.org' -Port 443 -WarningAction SilentlyContinue
        [PSCustomObject]@{
            Host             = 'community.chocolatey.org'
            TcpTestSucceeded = $r.TcpTestSucceeded
            RemoteAddress    = $r.RemoteAddress
        }
    }
    catch {
        [PSCustomObject]@{
            Host             = 'community.chocolatey.org'
            TcpTestSucceeded = $false
            Error            = $_.Exception.Message
        }
    }
}

$zipPath = "$OutDir.zip"
if ($Zip -or -not $PSBoundParameters.ContainsKey('Zip')) {
    if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
    Compress-Archive -Path $OutDir -DestinationPath $zipPath -Force
    Add-Content -Path $SummaryPath -Value "`nZIP: $zipPath"
}

Write-Host "`nDone." -ForegroundColor Green
Write-Host "  Folder: $OutDir"
if (Test-Path -LiteralPath $zipPath) {
    Write-Host "  ZIP   : $zipPath"
}
Write-Host "  Start with: $SummaryPath" -ForegroundColor Yellow
