#Requires -Version 5.1
<#
.SYNOPSIS
    Intune detection script for .NET Windows Desktop Runtime 10.x (when present on device).

.DESCRIPTION
    Exits 0 and prints the highest installed 10.x desktop runtime version when it meets the minimum.

.NOTES
    Minimum version: 10.0.15.
#>
$ErrorActionPreference = 'SilentlyContinue'
$minimum = [version]'10.0.15'
$root = Join-Path $env:ProgramFiles 'dotnet\shared\Microsoft.WindowsDesktop.App'
$hit = $null
if (Test-Path -LiteralPath $root) {
    $hit = Get-ChildItem -LiteralPath $root -Directory | ForEach-Object {
        try { [version]$_.Name } catch { $null }
    } | Where-Object { $_ -and $_.Major -eq 10 -and $_ -ge $minimum } | Sort-Object -Descending | Select-Object -First 1
}
if (-not $hit) { exit 0 }
Write-Output ("INSTALLED: Microsoft.WindowsDesktop.App {0}" -f $hit)
exit 0