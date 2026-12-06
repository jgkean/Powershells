<#
.SYNOPSIS
    Intune detection for 7-Zip (Chocolatey package: 7zip.install).
#>

$ErrorActionPreference = 'SilentlyContinue'

$ChocoPackageIds = @('7zip.install', '7zip')
$ChocoVersion    = '26.1.0'
$MinVersion      = '26.1.0'

function ConvertTo-NormalizedVersion {
    param([string]$RawVersion)

    if ([string]::IsNullOrWhiteSpace($RawVersion)) { return $null }

    $parts = ($RawVersion -replace '[^\d\.]', '') -split '\.' | Where-Object { $_ }
    if (-not $parts) { return $null }

    while ($parts.Count -lt 4) { $parts += '0' }

    try {
        return [Version]($parts[0..3] -join '.')
    }
    catch {
        return $null
    }
}

function Test-VersionMeetsTarget {
    param(
        [Version]$InstalledVersion,
        [string]$TargetVersion,
        [switch]$ExactMatch
    )

    if (-not $InstalledVersion) { return $false }

    $target = ConvertTo-NormalizedVersion -RawVersion $TargetVersion
    if (-not $target) { return $false }

    if ($ExactMatch) {
        return ($InstalledVersion -eq $target)
    }

    return ($InstalledVersion -ge $target)
}

function Get-ChocoPackageVersion {
    param(
        [string]$ChocoExe,
        [string[]]$PackageIds
    )

    foreach ($packageId in $PackageIds) {
        if ([string]::IsNullOrWhiteSpace($packageId)) { continue }

        $line = & $ChocoExe list $packageId --exact --limit-output --no-color 2>$null |
            Select-Object -First 1
        if ($line -match '^(?<id>[^|]+)\|(?<ver>.+)$') {
            return @{
                PackageId = $Matches['id'].Trim()
                Version   = $Matches['ver'].Trim()
            }
        }
    }

    return $null
}

function Get-SevenZipFileVersion {
    $paths = @(
        (Join-Path ${env:ProgramFiles} '7-Zip\7z.exe')
        (Join-Path ${env:ProgramFiles(x86)} '7-Zip\7z.exe')
    ) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }

    foreach ($path in $paths) {
        try {
            $ver = (Get-Item -LiteralPath $path).VersionInfo.ProductVersion
            if ($ver) {
                return @{
                    PackageId = '7z.exe'
                    Version   = $ver
                    Path      = $path
                }
            }
        }
        catch {
            continue
        }
    }

    return $null
}

# Require the actual 7-Zip binaries on disk — choco list alone can false-positive
# when Program Files was removed but the package entry remains.
$detected = Get-SevenZipFileVersion
if (-not $detected) { exit 0 }

$installedVer = ConvertTo-NormalizedVersion -RawVersion $detected.Version
if (-not $installedVer) { exit 0 }

$targetVersion = if (-not [string]::IsNullOrWhiteSpace($ChocoVersion)) { $ChocoVersion } else { $MinVersion }
$exactMatch    = -not [string]::IsNullOrWhiteSpace($ChocoVersion)

if (-not (Test-VersionMeetsTarget -InstalledVersion $installedVer -TargetVersion $targetVersion -ExactMatch:$exactMatch)) {
    exit 0
}

Write-Output ("INSTALLED: {0} v{1}" -f $detected.PackageId, $detected.Version)
exit 0
