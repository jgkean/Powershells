<#
    Remove-EdgeLocalNetworkAccessAllowedForUrlsPolicy.ps1

    Intune > Devices > Scripts and remediations > Platform scripts (PowerShell)

    Removes the stale Edge policy key LocalNetworkAccessAllowedForUrls when present.
    The Microsoft Edge Settings catalog policy owns the URL list. This key is a
    leftover machine policy that replaces that list with a shorter one.

    RECOMMENDED SETTINGS:
      Run this script using the logged on credentials : No   (runs as SYSTEM)
      Enforce script signature check                  : No
      Run script in 64 bit PowerShell Host            : Yes

    Idempotent: a missing key reports success.
#>

$ErrorActionPreference = 'Stop'

$PolicyKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge\LocalNetworkAccessAllowedForUrls'

if (-not (Test-Path -LiteralPath $PolicyKey)) {
    Write-Output "Policy key not present - nothing to remove: $PolicyKey"
    exit 0
}

Remove-Item -LiteralPath $PolicyKey -Recurse -Force
Write-Output "Removed: $PolicyKey"
exit 0
