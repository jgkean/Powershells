#Requires -RunAsAdministrator
#Requires -Version 5.1

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$config = Import-PowerShellDataFile (Join-Path $PSScriptRoot 'choco-package.psd1')
$pkgIds = @()
if ($config.ChocoPackageIds) { $pkgIds += @($config.ChocoPackageIds) }
if ($config.ChocoPackageId) { $pkgIds += $config.ChocoPackageId }
$pkgIds = $pkgIds | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique
if (-not $pkgIds) { $pkgIds = @($config.ChocoPackageId) }

$choco  = Join-Path $env:ProgramData 'chocolatey\bin\choco.exe'

if (-not (Test-Path -LiteralPath $choco)) {
    Write-Output 'Chocolatey not installed; nothing to uninstall.'
    exit 0
}

foreach ($pkgId in $pkgIds) {
    $args = @('uninstall', $pkgId, '-y', '--exact', '--no-progress', '--force')
    if (-not [string]::IsNullOrWhiteSpace($config.SourceName)) {
        $args += @('--source', $config.SourceName)
    }
    & $choco @args
    $code = if ($null -ne $LASTEXITCODE) { $LASTEXITCODE } else { 0 }
    if ($code -notin 0, 1641, 3010) { exit 1 }
}
exit 0
