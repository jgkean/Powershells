# Your Org Windows Shell Preferences

Applies the two Windows 11 user preferences that do not have supported Intune
CSP settings:

- Left-align Start/taskbar (`TaskbarAl=0`)
- Restore the classic Explorer context menu

The script runs as SYSTEM, updates existing profiles and `C:\Users\Default`,
then stages a scheduled task that reapplies both values at every user logon.

## Intune settings

- Run using logged-on credentials: **No**
- Enforce script signature check: **No**
- Run in 64-bit PowerShell: **Yes**
- Pilot group: `Your Org Intune Pilot Group`
- Production assignment: none until explicit approval

## Commands

```powershell
.\Set-OrgWindowsShellPreferences.ps1 -Mode Install
.\Set-OrgWindowsShellPreferences.ps1 -Mode User
.\Set-OrgWindowsShellPreferences.ps1 -Mode Validate
.\Set-OrgWindowsShellPreferences.ps1 -Mode Remove
```

Log: `C:\ProgramData\YourOrg\Logs\WindowsShellPreferences.log`

State: `HKLM:\SOFTWARE\YourOrg\WindowsShellPreferences`

Task: `Your Org - Windows Shell Preferences`

Explorer may require sign-out or restart before both changes are visible.
