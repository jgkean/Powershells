#Requires -RunAsAdministrator
#Requires -Version 5.1
<#
.SYNOPSIS
    Install a Chocolatey package for Intune Win32 (requires Chocolatey CLI on device).
#>

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$scriptRoot = $PSScriptRoot
$configPath = Join-Path $scriptRoot 'choco-package.psd1'
$logPath    = Join-Path $env:TEMP 'ChocoApp-Intune-Install.log'

function Write-InstallLog {
    param([string]$Message)
    $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Add-Content -LiteralPath $logPath -Value $line -Encoding UTF8
    Write-Output $line
}

function Wait-ForChocolatey {
    param([int]$TimeoutMinutes = 10)

    $deadline = (Get-Date).AddMinutes($TimeoutMinutes)
    $candidates = @(
        (Join-Path $env:ProgramData 'chocolatey\bin\choco.exe')
        (Join-Path $env:ChocolateyInstall 'bin\choco.exe')
    )

    while ((Get-Date) -lt $deadline) {
        foreach ($path in $candidates) {
            if ($path -and (Test-Path -LiteralPath $path)) {
                return $path
            }
        }
        Write-InstallLog 'Waiting for Chocolatey CLI...'
        Start-Sleep -Seconds 15
    }

    throw 'Chocolatey is not installed after waiting. Deploy the Chocolatey 2.7.2 Intune app first.'
}

function Get-PackageIdsToCheck {
    param($Config)

    $ids = @()
    if ($Config.ChocoPackageIds) { $ids += @($Config.ChocoPackageIds) }
    if ($Config.ChocoPackageId) { $ids += $Config.ChocoPackageId }
    ($ids | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
}

function Get-InstalledChocoVersion {
    param([string]$ChocoExe, [string[]]$PackageIds)

    foreach ($packageId in $PackageIds) {
        $line = & $ChocoExe list --local-only $packageId --exact --limit-output --no-color 2>$null |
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

function Test-SevenZipFileInstalled {
    param([string]$TargetVersion)

    $paths = @(
        (Join-Path ${env:ProgramFiles} '7-Zip\7z.exe')
        (Join-Path ${env:ProgramFiles(x86)} '7-Zip\7z.exe')
    ) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }

    foreach ($path in $paths) {
        $ver = (Get-Item -LiteralPath $path).VersionInfo.ProductVersion
        if ($ver -and (-not $TargetVersion -or ($ver -replace '[^\d\.]', '') -like "$($TargetVersion -replace '[^\d\.]', '')*")) {
            return @{ PackageId = '7z.exe'; Version = $ver; Path = $path }
        }
    }

    return $null
}

try {
    [System.Net.ServicePointManager]::SecurityProtocol = `
        [System.Net.ServicePointManager]::SecurityProtocol -bor 3072

    if (-not (Test-Path -LiteralPath $configPath)) {
        throw "Missing config: $configPath"
    }

    $config = Import-PowerShellDataFile $configPath
    $pkgId  = $config.ChocoPackageId
    if ([string]::IsNullOrWhiteSpace($pkgId)) {
        throw 'ChocoPackageId is not set in choco-package.psd1'
    }

    $packageIds = Get-PackageIdsToCheck -Config $config
    $waitMinutes = if ($config.ChocoWaitMinutes) { [int]$config.ChocoWaitMinutes } else { 10 }

    $choco = Wait-ForChocolatey -TimeoutMinutes $waitMinutes
    Write-InstallLog "=== Choco install start: $pkgId ==="

    if (-not [string]::IsNullOrWhiteSpace($config.ChocoVersion)) {
        $fileInstalled = Test-SevenZipFileInstalled -TargetVersion $config.ChocoVersion
        if ($fileInstalled) {
            Write-InstallLog "Already installed on disk: $($fileInstalled.Path) v$($fileInstalled.Version)"
            exit 0
        }
    }

    $args = @(
        'install', $pkgId,
        '-y', '--exact', '--no-progress', '--force',
        '--execution-timeout=3600'
    )
    if (-not [string]::IsNullOrWhiteSpace($config.ChocoVersion)) {
        $args += "--version=$($config.ChocoVersion)"
    }
    if (-not [string]::IsNullOrWhiteSpace($config.SourceName)) {
        $args += @('--source', $config.SourceName)
    }
    if (-not [string]::IsNullOrWhiteSpace($config.InstallParams)) {
        $args += ($config.InstallParams -split '\s+(?=--)' | Where-Object { $_ })
    }

    $maxAttempts = 3
    for ($attempt = 1; $attempt -le $maxAttempts; $attempt++) {
        Write-InstallLog ("Attempt {0}/{1}: {2} {3}" -f $attempt, $maxAttempts, $choco, ($args -join ' '))
        & $choco @args
        $code = if ($null -ne $LASTEXITCODE) { $LASTEXITCODE } else { 0 }

        if ($code -in 0, 1641, 3010) {
            $installed = Get-InstalledChocoVersion -ChocoExe $choco -PackageIds $packageIds
            if (-not $installed) {
                $installed = Test-SevenZipFileInstalled -TargetVersion $config.ChocoVersion
            }
            if (-not $installed) {
                throw 'Install reported success but 7-Zip was not detected afterward.'
            }

            Write-InstallLog "=== Choco install success: $($installed.PackageId) v$($installed.Version) (exit $code) ==="
            exit $code
        }

        if ($code -eq 1618 -and $attempt -lt $maxAttempts) {
            Write-InstallLog "Another install in progress (1618); retrying in 60s..."
            Start-Sleep -Seconds 60
            continue
        }

        throw "choco install exited with code $code"
    }
}
catch {
    Write-InstallLog "ERROR: $($_.Exception.Message)"
    exit 1
}
