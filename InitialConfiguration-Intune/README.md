# Autopilot Initial Configuration

This folder documents and deploys the native Intune policy layer.

## Objects

- `Monte Rosa - Windows 11 Core UX` — Settings Catalog:
  - Widgets not allowed
  - OneDrive file sync disabled
- `Monte Rosa - Windows 11 Hide Task View` — custom profile:
  - `./Device/Vendor/MSFT/Policy/Config/Start/HideTaskViewButton = 1`
  - This supported CSP is not exposed in Settings Catalog.
- `Monte Rosa - Office Taskbar Pins` — supported Start/StartLayout CSP:
  - New Outlook, Word, Excel, PowerPoint, Teams. Outlook (classic) is not pinned.
  - `PinGeneration=1` permits users to unpin
  - Delivered as a custom profile because the tenant API repeatedly stalled
    creating the equivalent Settings Catalog Start Layout instance
- `Monte Rosa - Windows 11 24H2 and 25H2` — assignment filter:
  - OS builds `10.0.26100` and `10.0.26200`

## Assignment safety

The deployment script assigns every object only to:

`JK Intune Deployment Perfecting` (`24bf5088-5f01-46d9-acd0-d12a81561ba9`)

It does not assign anything to `MRTX-SG-Autopilot`, and it does not change ESP.

## Deployment

```powershell
.\InitialConfiguration-Intune\Deploy-InitialConfigurationPolicies.ps1
```

Created IDs are saved to `deployed-objects.json`.

Office shortcuts/AUMIDs must exist before a pin appears. Intune will reprocess
the Start layout after Microsoft 365 Apps and Teams installation.

## Pilot validation

Run as the enrolled user after Intune app/configuration status settles:

```powershell
.\Test-InitialConfiguration.ps1
```

The report is written to:

`C:\ProgramData\MonteRosa\InitialConfiguration\Validation.json`

The script validates policy registry state, shell settings, OneDrive removal
and overlay cleanup, Egnyte overlay priority, McAfee/Trellix absence, and
endpoint protection health. Visual taskbar/context-menu checks remain manual.
