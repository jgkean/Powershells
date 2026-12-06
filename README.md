# Powershells

PowerShell scripts for Microsoft 365 and Intune endpoint automation, written by [Jon Kean](https://github.com/jgkean).

Jon is a senior systems and IT automation professional who builds practical tools for Windows device provisioning, Intune remediations, and day-to-day Microsoft 365 operations. This repository is a growing public portfolio of that work.

## Scripts

| Script | What it does | Requirements |
| --- | --- | --- |
| [Detect-AutopilotFirstRun.ps1](AutopilotFirstRun-Remediation/Detect-AutopilotFirstRun.ps1) | Intune detection for Autopilot first-run readiness (.NET, Twingate, Egnyte). | PowerShell 5.1+, SYSTEM, Intune Remediation |
| [Remediate-AutopilotFirstRun.ps1](AutopilotFirstRun-Remediation/Remediate-AutopilotFirstRun.ps1) | Paired remediation: IME restart, Win32 GRS cleanup, MDM re-enroll. | Same as detect script |
| [Set-OrgWindowsBaseline.ps1](WindowsBaseline-PlatformScript/Set-OrgWindowsBaseline.ps1) | Windows 11 baseline: apps, OneDrive, shell, power; Audit/Apply/Validate. | Elevated SYSTEM or OOBE; set `$OrgName` |
| [Set-OrgWindowsShellPreferences.ps1](WindowsShellPreferences-PlatformScript/Set-OrgWindowsShellPreferences.ps1) | Per-user shell prefs via logon task (taskbar, classic menu). | SYSTEM Install/Remove; set `$OrgName` |
| [Disable-SmartAppControl.ps1](SmartAppControl-PlatformScript/Disable-SmartAppControl.ps1) | Disables Smart App Control (registry policy state 0). | SYSTEM; set `$OrgName` for logging |
| [deviceRename.ps1](DeviceRename-PlatformScript/deviceRename.ps1) | Renames device to `ORGX-<user>-<model>` after Entra join. | SYSTEM platform script; configure prefix |
| [Sync-DeviceRenamePrimaryUser.ps1](DeviceRename-PrimaryUserSync/Sync-DeviceRenamePrimaryUser.ps1) | Graph-based rename sync when Intune primary user drifts. | Graph + `Ensure-M365Admin.ps1`; dry-run by default |
| [Deploy-InitialConfigurationPolicies.ps1](InitialConfiguration-Intune/Deploy-InitialConfigurationPolicies.ps1) | Deploys pilot Intune UX/taskbar policies via Graph. | Graph; `-OrgLabel`, `-M365AuthScriptPath` |
| [Test-InitialConfiguration.ps1](InitialConfiguration-Intune/Test-InitialConfiguration.ps1) | Writes validation JSON for initial-configuration assignments. | Graph (when verifying tenant) |
| [Remove-ChromeLocalNetworkAccessAllowedForUrlsPolicy.ps1](Chrome-RemoveLocalNetworkAccessPolicy-PlatformScript/Remove-ChromeLocalNetworkAccessAllowedForUrlsPolicy.ps1) | Removes Chrome local-network access URL policy (machine). | SYSTEM |
| [Remove-EdgeLocalNetworkAccessAllowedForUrlsPolicy.ps1](Edge-RemoveLocalNetworkAccessPolicy-PlatformScript/Remove-EdgeLocalNetworkAccessAllowedForUrlsPolicy.ps1) | Removes Edge local-network access URL policy (machine). | SYSTEM |
| [Detect-DotNetDesktop6.ps1](DotNetDesktop6-Intune-v1/Detect-DotNetDesktop6.ps1) | Detects .NET Desktop Runtime 6.x (≥ 6.0.32). | Intune detection script |
| [Detect-DotNetDesktop8.ps1](DotNetDesktop8-Intune-v1/Detect-DotNetDesktop8.ps1) | Detects .NET Desktop Runtime 8.x (≥ 8.0.19). | Intune detection script |
| [Detect-DotNetDesktop10.ps1](DotNetDesktop10-Intune-v1/Detect-DotNetDesktop10.ps1) | Detects .NET Desktop Runtime 10.x (≥ 10.0.15). | Intune detection script |
| [Build-IntuneWin.ps1](DotNetDesktop8-Intune-v1/Build-IntuneWin.ps1) | Builds `.intunewin` for dotnet/desktop packages (same pattern in v6/v10/7zip folders). | Windows; IntuneWinAppUtil.exe |
| [Detect-7zip.ps1](7zip-Intune-v1/Detect-7zip.ps1) | Intune detection for 7-Zip via Chocolatey package id. | SYSTEM |
| [Install-ChocoApp.ps1](7zip-Intune-v1/Install-ChocoApp.ps1) | Installs pinned Chocolatey package(s) for Win32 deploy. | SYSTEM, Chocolatey |
| [Uninstall-ChocoApp.ps1](7zip-Intune-v1/Uninstall-ChocoApp.ps1) | Uninstalls Chocolatey package(s) from psd1 config. | Administrator |
| [Collect-7zipDiagnostics.ps1](7zip-Intune-v1/Collect-7zipDiagnostics.ps1) | Collects logs/state for 7-Zip Intune troubleshooting. | Administrator |
| [Test-7zipIntuneCycle.ps1](7zip-Intune-v1/Test-7zipIntuneCycle.ps1) | Local test harness for install/upgrade cycle. | Lab machine |
| [Verify-HolidayBlastTests.ps1](holidays/okta-workflows/Verify-HolidayBlastTests.ps1) | Read-only Graph check of calendar events vs sample holiday CSV. | Graph token; sample CSV under `holidays/` |

Folder-level README files document assignment, prefixes (`$OrgName`, device name prefix), and safety notes where non-obvious.

## Autopilot first-run remediation

During Autopilot, Win32 app installs can stall. The detection script checks whether the device is actually ready, and the remediation script asks Intune to try again, with a hard stop after six attempts.

The detection script treats the device as ready only when all of the following are true:

- .NET Windows Desktop Runtime 8.x is installed at version 8.0.19 or later
- .NET Windows Desktop Runtime 6.x is installed at version 6.0.32 or later
- Twingate is installed (binary or service, plus a matching Add/Remove Programs entry)
- Egnyte Desktop App is installed (required service and binary, version 4.6.0.203 or later)

If `msiexec`, `AgentExecutor`, or `TwingateWindowsInstaller` is running, detection exits as compliant with the output `BUSY` so remediation does not interrupt an install already in progress. A registry stamp under `HKLM:\SOFTWARE\<YourOrg>\AutopilotBootstrap` stores `RemediationAttempts`. Once that value reaches 6, detection exits as compliant with `ATTEMPT_LIMIT` and no further remediations run.

Replace `YourOrg` in the `$OrgName` variable in both scripts before deploying. The default placeholder is `YourOrg`.

### Usage

Assign the pair in Intune as a Remediation, with `Detect-AutopilotFirstRun.ps1` as the detection script and `Remediate-AutopilotFirstRun.ps1` as the remediation script. Run in 64-bit PowerShell. No arguments are required.

You can also run them locally as Administrator for testing:

```powershell
# Detection
# Exit 0 with COMPLIANT, BUSY, or ATTEMPT_LIMIT — Intune will not remediate
# Exit 1 — not ready, Intune will run the remediation script
.\Detect-AutopilotFirstRun.ps1

# Remediation
# Exit 0 with RETRY_REQUESTED attempt=<n>
.\Remediate-AutopilotFirstRun.ps1
```

Detection outputs:

| Output | Exit code | Meaning |
| --- | --- | --- |
| `COMPLIANT` | 0 | All required components are present |
| `BUSY` | 0 | An installer process is running; try again later |
| `ATTEMPT_LIMIT` | 0 | Remediation has already been attempted 6 times |
| _(no output)_ | 1 | Not ready; Intune should run remediation |

Remediation writes a timestamped log under `C:\ProgramData\<YourOrg>\AutopilotBootstrap\Remediation.log` and writes `RETRY_REQUESTED attempt=<n>` to the pipeline.

## Holidays and Okta Workflows

Sample multi-site holiday tables (`holidays/*.csv`, `holidays/*.json`) and an importable Okta Workflows folder (`holidays/okta-workflows/`) demonstrate stamping Outlook calendar events from Graph. **Replace** connection names, table data, test mailboxes, and Entra group IDs with your own tenant values before use. See [holidays/okta-workflows/README-IMPORT.md](holidays/okta-workflows/README-IMPORT.md).

## Publishing hygiene

This repository is **public**. Before uploading scripts or data:

- Scrub organization names, tenant-specific hostnames, and internal paths (use a top-of-script variable such as `$OrgName`, defaulting to `YourOrg`).
- Do not commit API keys, passwords, certificates, or Graph/Intune export files with real user or device identifiers.
- Remember that **git history stays public** unless rewritten. Older commits may still contain identifiers removed from the latest files.

## Safety

The remediation script is intentionally aggressive. It stops the Intune Management Extension service, force-stops `AgentExecutor`, deletes Intune Win32 app GRS registry keys, and starts `deviceenroller.exe` for Microsoft MDM enrollments. Run it only as an Intune Remediation (or as SYSTEM/Administrator in a test lab), and pilot it on a small device group before any broad assignment. Do not run it casually on a production machine.

The Windows baseline script removes inbox apps and can uninstall OneDrive; review Audit output before Apply.

## License

This project is released under the [MIT License](LICENSE).