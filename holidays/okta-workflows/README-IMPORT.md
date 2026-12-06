# Import MRT Holiday Calendar into Okta Workflows

Okta does not paste a flow from a chat code block. Import the file.

**Use this file** (the first package 500'd because it contained HTTP/Okta cards your org cannot remap):

`MRT-Holiday-Calendar-safe.folder`

Fallback if even that fails: `MRT-Holiday-Calendar-tableonly.folder` (table + folder only).

## What imports

| Item | Type | Notes |
|---|---|---|
| MRT Holiday Calendar | Folder | New folder |
| MRT Holidays 2026 | Table | Schema only. Rows are empty. |
| Stamp holidays for one user | Helper flow | The work |
| On Office 365 assigned | Event flow | Trigger. Leave **OFF**. |

Connections and table rows never survive export/import. That is normal.

## Import

1. Workflows console → folder **Actions → Import**.
2. Choose `MRT-Holiday-Calendar.folder`.
3. If HTTP Raw Request cards fail to remap, delete those three cards and add **API Connector → Raw Request** again. The Comment cards have the exact URLs.

## After import (required)

### 1. Table rows

Open **MRT Holidays 2026 → Import** and load:

`C:\Users\Admin-JonKean\Desktop\Powershell\holidays\mrt-holidays-2026.csv`

42 rows. Columns: `date`, `boston`, `basel`, `name_boston`, `name_basel`, `client_id`.

### 2. Microsoft Graph connection

Create an API Connector (OAuth 2.0 client credentials) named **Microsoft Graph**:

- Token URL: `https://login.microsoftonline.com/<tenant-id>/oauth2/v2.0/token`
- Client ID / secret: Entra app **MRT Holiday Calendar**
- Scope: `https://graph.microsoft.com/.default`

Application permissions (admin consent):

- `User.Read.All`
- `MailboxSettings.Read`
- `Calendars.ReadWrite`

Assign that connection on the three Raw Request cards in the helper.

### 3. Helper test (Marco Polo only)

Run **Stamp holidays for one user**:

- `upn` = `marco.polo@monterosatx.com`
- `allow_temp` = `true`

Confirm GET user and GET mailboxSettings return 200 before you map the POST event card. Do not write production calendars from this test.

### 4. Wire remaining cards (flopack, not clicks)

Do not map For Each / Search Rows by clicking the canvas. Export the saved
flow, edit `holidays\okta-workflows\stampHolidaysForOneUser-tableparent-v2.flow`
(or a newer export), import a new version into **MRT Holidays All Company
blast**. Point Search Rows at **MRT Holidays 2026 Blast** (already copied).
Assign **MRT Holiday Calendar** on Raw Request if import drops the connection.
Leave the flow **OFF**.

### 5. Event trigger (only after Marco Polo looks right)

On **On Office 365 assigned**:

1. Assign your Okta connection.
2. Application = Office 365. Instance = Monte Rosa Office 365 (not the template `okta_flow_sso`).
3. Add **Call Flow** → Stamp holidays for one user.
4. Map Okta User **Alternate ID** → `upn`. Set `allow_temp` = `false`.
5. Turn the event flow **ON** only after the helper is verified.

## Graph bodies (already on Compose cards)

GET user:

```
https://graph.microsoft.com/v1.0/users/{upn}?$select=id,userPrincipalName,city,onPremisesExtensionAttributes
```

GET mailbox:

```
https://graph.microsoft.com/v1.0/users/{upn}/mailboxSettings
```

POST event:

```json
{
  "subject": "Holiday - New Year's Day",
  "isAllDay": true,
  "showAs": "busy",
  "transactionId": "MRT-Holiday-2026-01-01",
  "start": { "dateTime": "2026-01-01T00:00:00.0000000", "timeZone": "UTC" },
  "end": { "dateTime": "2026-01-02T00:00:00.0000000", "timeZone": "UTC" }
}
```
