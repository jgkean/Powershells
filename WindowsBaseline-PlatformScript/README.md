# Monte Rosa Windows Baseline

Comprehensive Windows 11 cleanup and configuration script for OOBE or Intune:

`Set-MonteRosaWindowsBaseline.ps1`

The PowerShell file is the only runtime payload. It supports Windows 11 Pro and
Enterprise, including mixed 24H2/25H2 environments.

## Safety behavior

- Run `Audit` before `Apply` on an existing computer.
- OneDrive removal assesses Desktop, Documents, Pictures, Downloads, Music,
  Videos, Camera Roll, Screenshots, and Saved Pictures, including modern
  GUID-based Known Folder Move registry values.
- Removal is blocked when a OneDrive-redirected folder contains data.
- `-MigrateKnownFolders` permits a copy-first migration only when all files are
  local, the assessment is within its bounded scan, and the destination has no
  top-level naming collisions.
- Files marked Offline, Recall-on-access/open, or Unpinned are treated as
  cloud-only and are never copied automatically. A bare ReparsePoint attribute
  is not treated as proof that a hydrated file is cloud-only.
- Source OneDrive data directories are never deleted, including after a
  successful copy. Existing non-OneDrive custom redirects are preserved.
- OOBE network bypass is opt-in and is suppressed when Entra/domain join, MDM,
  or an Autopilot profile is detected locally.
- The script never forces a restart except for an explicitly requested,
  eligible OOBE network bypass.

## Elevated local testing

```powershell
cd C:\Users\Admin-JonKean\Desktop\IntuneDeploy\WindowsBaseline-PlatformScript

# Read-only inventory and safety report
.\Set-MonteRosaWindowsBaseline.ps1 -Mode Audit

# Preview intended changes
.\Set-MonteRosaWindowsBaseline.ps1 -Mode Apply -WhatIf

# Apply without attempting the OOBE network bypass
.\Set-MonteRosaWindowsBaseline.ps1 -Mode Apply

# Verify machine-level compliance
.\Set-MonteRosaWindowsBaseline.ps1 -Mode Validate
```

Reports and logs:

- `C:\ProgramData\MonteRosa\WindowsBaseline\*.json`
- `C:\ProgramData\MonteRosa\Logs\WindowsBaseline.log`

After applying to a computer with an active user session, sign out and back in
so Explorer reloads known folders, taskbar settings, and shell extensions.

## OOBE

At OOBE, press Shift+F10 and locate the USB drive containing the script:

```cmd
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "D:\Set-MonteRosaWindowsBaseline.ps1" -Mode Audit
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "D:\Set-MonteRosaWindowsBaseline.ps1" -Mode Apply -EnableOobeNetworkBypass
```

If the safety and enrollment checks pass, the script sets the registry
equivalent of `OOBE\BYPASSNRO` and restarts after ten seconds. Microsoft removed
`BypassNRO.cmd` from newer Windows builds, and the underlying registry behavior
is undocumented, so it must be retested for each Windows feature release.

Do not request the bypass on a device intended to continue immediately through
Autopilot. A downloaded Autopilot profile suppresses it automatically, but a
cloud registration that has not reached the device cannot be detected offline.

## Intune platform script

Recommended settings:

- Run this script using the logged-on credentials: **No**
- Enforce script signature check: **No**
- Run script in 64-bit PowerShell host: **Yes**
- Pilot assignment: `Intune_JK-TestingUser`

Create a new platform script:

```powershell
cd C:\Users\Admin-JonKean\Desktop\IntuneDeploy

.\Invoke-IntuneManagement.ps1 -Op PlatformScript `
  -ScriptPath '.\WindowsBaseline-PlatformScript\Set-MonteRosaWindowsBaseline.ps1' `
  -DisplayName 'Monte Rosa Windows Baseline 1.0.0' `
  -Description 'Business-safe Windows 11 cleanup, guarded OneDrive removal, shell baseline, and AC power configuration.' `
  -ScriptRunAs system
```

The OOBE bypass switch is not supplied through Intune. An enrolled machine
therefore never attempts that phase.

## Result states

`HKLM:\SOFTWARE\MonteRosa\WindowsBaseline`

- `State=Complete`: all safety-critical phases completed.
- `State=Blocked`: redirected OneDrive data or another critical error prevented
  safe completion.
- `Version=1.0.0`
- `LastRunUtc=<timestamp>`

Exit codes:

- `0`: success
- `1`: script/configuration error or failed validation
- `2`: OneDrive removal deliberately blocked to protect redirected data

## Deliberate exclusions

- Microsoft Store, App Installer/WinGet, Edge, WebView2, Windows Security,
  framework packages, Calculator, Photos, Notepad, Terminal, Snipping Tool,
  Paint, and media codecs are retained.
- Microsoft 365 `OnlineStorage` is not changed in v1. Hiding all Microsoft cloud
  locations from Office must be tested separately against Egnyte Microsoft
  Office (Legacy) co-editing.
- Modern Standby is not disabled. Firmware-level sleep behavior is left intact.
- App removal is not treated as reversibly restorable; Windows Store or Intune
  should be used if a removed app is later required.
