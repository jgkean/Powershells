#Requires -Version 5.1
<#
.SYNOPSIS
    Intune detection script for .NET Windows Desktop Runtime 8.x.

.DESCRIPTION
    Exits 0 and prints the installed 8.x desktop runtime version when it meets the minimum.
    Exits 0 with no output when the runtime folder is missing or no qualifying version is found
    (Intune treats exit 0 without matching output as not detected for some rules; confirm your assignment).

.NOTES
    Minimum version: 8.0.19. Designed for Win32 app or requirement rules in Intune.
#>
$ErrorActionPreference = 'SilentlyContinue'
$minimum = [version]'8.0.19'
$root = Join-Path $env:ProgramFiles 'dotnet\shared\Microsoft.WindowsDesktop.App'
$hit = $null
if (Test-Path -LiteralPath $root) {
    $hit = Get-ChildItem -LiteralPath $root -Directory | ForEach-Object {
        try { [version]$_.Name } catch { $null }
    } | Where-Object { $_ -and $_.Major -eq 8 -and $_ -ge $minimum } | Sort-Object -Descending | Select-Object -First 1
}
if (-not $hit) { exit 0 }
Write-Output ("INSTALLED: Microsoft.WindowsDesktop.App {0}" -f $hit)
exit 0