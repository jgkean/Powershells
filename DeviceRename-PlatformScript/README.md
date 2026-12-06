# Device Rename (Intune platform script)

Hardened `deviceRename.ps1` for Monte Rosa. Uploaded to the existing Intune platform script **Device Rename** (keeps current group assignments).

| Field | Value |
|-------|--------|
| Intune Script ID | `ef2e085e-7abd-4b96-b459-dd95f49067b4` |
| Display name | Device Rename |
| Run as | System |
| Local script | `deviceRename.ps1` |

## Naming rules

Pattern: `MRTX-<user>-<model>` (uppercase), max **15** characters (NetBIOS).

| Part | Source | Notes |
|------|--------|--------|
| Prefix | `MRTX` | Configurable in script settings |
| User | Entra JoinInfo `UserEmail` local-part | Strips `@domain`; removes chars other than `A–Z`, `0–9`, `-`; truncated to fit 15-char total |
| Model | Lenovo marketing name (`Win32_ComputerSystemProduct.Version`) or OEM model | Sanitized; max 5 chars |

Hyphens between parts are reserved in the length budget (fixes the old off-by-two bug).

If model cannot be determined: `MRTX-<user>` (still ≤15).

### Examples

| UserEmail local-part | Model token | Result | Len |
|----------------------|-------------|--------|-----|
| `jkean` | `T14S` | `MRTX-JKEAN-T14S` | 15 |
| `a_jon_kean` | `T14S` | `MRTX-AJONK-T14S` | 15 |
| `jon.kean` | `X1` | `MRTX-JONKEAN-X1` | 15 |
| `short` | *(empty)* | `MRTX-SHORT` | 10 |

Interactive dry-run (no rename / no registry write):

```powershell
.\deviceRename.ps1 -WhatIf
```

## Registry

`HKLM:\SOFTWARE\Pliancy\Configurations` → value `DeviceRename`

| Value | Meaning |
|-------|---------|
| `PendingReboot` | `Rename-Computer` succeeded; new name applies after reboot |
| `Done` | Current hostname already matches target (or legacy complete) |

Script does **not** force a reboot (safe during Autopilot/ESP). Intune may show success while the old name is still live until the next reboot.

## Logging

`C:\ProgramData\MonteRosa\Logs\DeviceRename.log`

## Assignments (unchanged)

Include: `MRTX-SG-Autopilot`, `MRTX-INTUNE-BASEL-USERS`, `MRTX-INTUNE-CAMBRIDGE-USERS`  
Exclude: `MRTx_LabLoanerMachines`, `MRTx_EnterpriseLoanerMachines`

## Publish / update

```powershell
cd C:\Users\Admin-JonKean\Desktop\IntuneDeploy

.\Invoke-IntuneManagement.ps1 -Op PlatformScript `
  -ScriptPath '.\DeviceRename-PlatformScript\deviceRename.ps1' `
  -DisplayName 'Device Rename' `
  -Description 'MRTX-USER-MODEL rename after Entra join. Sanitized NetBIOS name, ProgramData log, PendingReboot/Done registry markers. No forced reboot.' `
  -ScriptRunAs system `
  -ScriptId 'ef2e085e-7abd-4b96-b459-dd95f49067b4' `
  -UpdateExisting
```

## Fixes vs previous script

- Registry completion marker was dead code (after `exit`); now written on success paths
- Length math accounts for both hyphens
- Hostname sanitization (dots/underscores/etc.)
- Logs under ProgramData instead of SYSTEM `LOCALAPPDATA`
- CIM instead of WMI; safer model parsing
- `-WhatIf` for local testing
