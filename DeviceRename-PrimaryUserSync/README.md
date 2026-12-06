# Device Rename - Primary User Sync

Server-side companion to `DeviceRename-PlatformScript\deviceRename.ps1`. That script runs locally
on the device at enrollment time and names it after whoever completed the Entra join - fine in the
common case, but it has no way to see a primary user that's assigned **after** enrollment, and no
way to recognize "no primary user" as an intentional shared/lab/loaner state.

This script runs from an admin workstation (Graph access, not on the device) and reconciles device
names against the device's **current Intune primary user** on demand.

## Rules

- No primary user assigned -> device is skipped entirely (treated as an intentionally shared device,
  never renamed based on absence of a primary user).
- Device is a member of `YourOrg_LabLoanerMachines` or `YourOrg_EnterpriseLoanerMachines` -> always skipped,
  same exclusion scope as the local platform script's Intune assignment.
- ACF computers are always skipped: a device name with an `ACF` token (`ORGX-BOS-ACF-01`,
  `ORGX-ACF-LAP-02`) or a primary user of `contractor@`.
- These device names are always skipped: `Example-LabPC`, `ORGX-TESTDESK-PC`, `ORGX-BSL-SPARE1`,
  `EXAMPLE-LAPTOP-01`, `EXAMPLE-LAPTOP-02`, `EXAMPLE-LAPTOP-03` (configure in `$excludedDeviceNames`).
- Primary users `lab@`, `lab2@`, `lab3@`, `lab4@`, and the same pattern are always skipped.
- Primary user is read from the assigned-user relationship (`/managedDevices/{id}/users`).
- Devices with no check-in, or a check-in older than 45 days, are skipped.
- Device's Entra `trustType` isn't `AzureAd` (e.g. hybrid-joined, or Workplace/BYOD-registered) ->
  skipped and logged. Microsoft Graph's `setDeviceName` action only supports corporate-owned,
  cloud-native (Azure AD joined) Windows devices.
- Device already named `ORGX-<user>-<model...>` -> the model segment is preserved exactly as-is
  (everything after the first hyphen group), only the `<user>` segment is recomputed from the
  current primary user. This avoids needing a "friendly model name" from Graph - Graph only exposes
  the raw hardware model/MTM code (e.g. `20U90030US`), not the nice abbreviation
  (`X1`/`P14S`/`E14`) that the local script derives from `Win32_ComputerSystemProduct.Version`.
- Device name doesn't fit that pattern at all (legacy name, `DESKTOP-xxxx`, no prefix) -> with
  `-IncludeLegacyNames`, falls back to `ORGX-<user>-PC`. Without that switch, these are skipped.
- Already matches the computed target -> no-op.

Rename is issued via the Graph beta action
`POST /deviceManagement/managedDevices/{id}/setDeviceName`. Per Microsoft's docs this applies at the
device's next natural restart (Accounts CSP) - it does **not** force an immediate reboot, matching
the local script's existing `Rename-Computer -Force` deferred-apply behavior.

Permission required: `DeviceManagementManagedDevices.PrivilegedOperations.All` (already granted to
the app registration used by `Ensure-M365Admin.ps1`).

## Usage

```powershell
# Dry run (default) - shows every planned rename, changes nothing
.\Sync-DeviceRenamePrimaryUser.ps1

# Dry run including legacy/non-conforming names (DESKTOP-xxxx, no-prefix names, etc.)
.\Sync-DeviceRenamePrimaryUser.ps1 -IncludeLegacyNames

# Actually apply the renames shown by the dry run
.\Sync-DeviceRenamePrimaryUser.ps1 -IncludeLegacyNames -Apply
```

## Status

Not yet scheduled - run manually on demand for now. The local `deviceRename.ps1` platform script is
left unchanged and keeps doing the fast, model-aware initial rename at enrollment time; this script
is the ongoing corrector for drift and for primary-user changes made after the fact.
