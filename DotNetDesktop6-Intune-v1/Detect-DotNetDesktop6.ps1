#Requires -Version 5.1
<#
.SYNOPSIS
    Intune detection script for .NET Windows Desktop Runtime 6.x.

.DESCRIPTION
    Exits 0 and prints the installed 6.x desktop runtime version when it meets the minimum.

.NOTES
    Minimum version: 6.0.32.
#>
$ErrorActionPreference = 'SilentlyContinue'
$minimum = [version]'6.0.32'
$root = Join-Path $env:ProgramFiles 'dotnet\shared\Microsoft.WindowsDesktop.App'
$hit = $null
if (Test-Path -LiteralPath $root) {
    $hit = Get-ChildItem -LiteralPath $root -Directory | ForEach-Object {
        try { [version]$_.Name } catch { $null }
    } | Where-Object { $_ -and $_.Major -eq 6 -and $_ -ge $minimum } | Sort-Object -Descending | Select-Object -First 1
}
if (-not $hit) { exit 0 }
Write-Output ("INSTALLED: Microsoft.WindowsDesktop.App {0}" -f $hit)
exit 0