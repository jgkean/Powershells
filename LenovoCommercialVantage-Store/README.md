# Lenovo Commercial Vantage — Microsoft Store app (Intune)

Non-PSADT deployment using **Microsoft Store app (new)** (`winGetApp` in Graph).

## App metadata

| Field | Value |
|-------|-------|
| Display name | Lenovo Commercial Vantage |
| Publisher | Lenovo |
| Store product ID | `9NR5B8GVVM13` |
| AppX package name | `E046963F.LenovoSettingsforEnterprise` |
| Store URL | https://apps.microsoft.com/detail/9nr5b8gvvm13 |
| Intune App ID | `785ce1e0-a640-439b-887b-d2b8bd3f70d7` |

## Deploy / update

From `IntuneDeploy` root:

```powershell
.\Invoke-IntuneManagement.ps1 -Op DeployStore `
    -DisplayName 'Lenovo Commercial Vantage' `
    -Publisher 'Lenovo' `
    -PackageIdentifier '9NR5B8GVVM13' `
    -AppId '785ce1e0-a640-439b-887b-d2b8bd3f70d7'
```

Use `-SkipAssign` to publish without changing assignments.

## Lenovo guidance (important)

Lenovo recommends the **enterprise Win32 package** (`VantageInstaller.exe`) for managed fleets, not the public Store build:

- Store install may **not** deploy Lenovo Vantage Service and add-ins reliably.
- Devices without a current Vantage Service may fail silently or need a separate Store app.
- See [Commercial Vantage deployment guide](https://docs.lenovocdrt.com/guides/cv/commercial_vantage/).

Use this Store app when you intentionally want the Microsoft Store (new) path — e.g. quick pilot on devices that already have Vantage Service. For full fleet coverage on Lenovo hardware, plan a Win32 package from Lenovo’s enterprise download (HF003321).

## Portal dependency option

In the Intune portal, open the app → **Properties** → **Dependencies** and enable **Allow installing Vantage dependencies** if offered. This is not exposed on the Graph `winGetApp` create API; configure in portal after deploy if needed.

## Test device sync

```powershell
Get-ScheduledTask -TaskName 'PushLaunch' | ForEach-Object {
    Start-ScheduledTask -TaskPath $_.TaskPath -TaskName $_.TaskName
}
Restart-Service IntuneManagementExtension -Force
```

Verify on device:

```powershell
Get-AppxPackage -Name E046963F.LenovoSettingsforEnterprise -AllUsers
```
