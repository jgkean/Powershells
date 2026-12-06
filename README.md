# Powershells

PowerShell scripts for Microsoft 365 and Intune endpoint automation, written by [Jon Kean](https://github.com/jgkean).

Jon is a senior systems and IT automation professional who builds practical tools for Windows device provisioning, Intune remediations, and day-to-day Microsoft 365 operations. This repository is a growing public portfolio of that work.

## Scripts

| Script | What it does | Requirements |
| --- | --- | --- |
| [Detect-AutopilotFirstRun.ps1](AutopilotFirstRun-Remediation/Detect-AutopilotFirstRun.ps1) | Intune detection script for Autopilot first-run readiness. Reports compliant when the required .NET Windows Desktop runtimes, Twingate, and Egnyte Desktop App are present; skips remediation when an installer is busy or the attempt cap is reached. | Windows, PowerShell 5.1+, intended to run as SYSTEM via Intune Remediations |
| [Remediate-AutopilotFirstRun.ps1](AutopilotFirstRun-Remediation/Remediate-AutopilotFirstRun.ps1) | Matching Intune remediation script. Increments a local attempt counter, restarts the Intune Management Extension, clears Win32 app GRS retry-block keys, and re-triggers MDM enrollment so Win32 apps can retry. | Same as the detection script; also needs `IntuneManagementExtension` and `deviceenroller.exe` |

These two scripts are a pair. Deploy them together as a single Intune Remediation (detection + remediation). Neither script takes command-line parameters; set the `$OrgName` variable at the top of both files to your organization name before deployment.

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

## Publishing hygiene

This repository is **public**. Before uploading scripts or data:

- Scrub organization names, tenant-specific hostnames, and internal paths (use a top-of-script variable such as `$OrgName`, defaulting to `YourOrg`).
- Do not commit API keys, passwords, certificates, or Graph/Intune export files (`.csv`, `.xml`, logs with user or device identifiers).
- Remember that **git history stays public** unless rewritten. Older commits may still contain identifiers removed from the latest files (for example a former organization name in early script versions).

## Safety

The remediation script is intentionally aggressive. It stops the Intune Management Extension service, force-stops `AgentExecutor`, deletes Intune Win32 app GRS registry keys, and starts `deviceenroller.exe` for Microsoft MDM enrollments. Run it only as an Intune Remediation (or as SYSTEM/Administrator in a test lab), and pilot it on a small device group before any broad assignment. Do not run it casually on a production machine.

## License

This project is released under the [MIT License](LICENSE).