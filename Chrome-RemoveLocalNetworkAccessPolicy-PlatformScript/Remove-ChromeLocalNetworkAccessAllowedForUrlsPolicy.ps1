<#
    Remove-ChromeLocalNetworkAccessAllowedForUrlsPolicy.ps1

    Intune > Devices > Scripts and remediations > Platform scripts (PowerShell)

    Removes the Chrome ADMX policy key LocalNetworkAccessAllowedForUrls when present.
    Use when retiring a configuration that allowed local network access for specific URLs.

    RECOMMENDED SETTINGS:
      Run this script using the logged on credentials : No   (runs as SYSTEM)
      Enforce script signature check                  : No
      Run script in 64 bit PowerShell Host            : Yes

    Idempotent: missing key reports success.
#>

$ErrorActionPreference = 'Stop'

$PolicyKey = 'HKLM:\SOFTWARE\Policies\Google\Chrome\LocalNetworkAccessAllowedForUrls'

if (-not (Test-Path -LiteralPath $PolicyKey)) {
    Write-Output "Policy key not present - nothing to remove: $PolicyKey"
    exit 0
}

Remove-Item -LiteralPath $PolicyKey -Recurse -Force
Write-Output "Removed: $PolicyKey"
exit 0
