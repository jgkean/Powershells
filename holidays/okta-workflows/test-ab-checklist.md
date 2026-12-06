# Flow A / B test checklist (Graph verify only)

Folder: **MRT Holidays All Company blast**. Keep every flow **OFF**. Click **Run** on A or B; do not enable. **Flow C stays OFF.**

Do not delete calendar events. After each Run, re-check Graph with:

```powershell
& "$HOME\Desktop\Powershell\holidays\okta-workflows\Verify-HolidayBlastTests.ps1" -User mpolo@monterosatx.com
```

Optional Full Time check:

```powershell
& "$HOME\Desktop\Powershell\holidays\okta-workflows\Verify-HolidayBlastTests.ps1" -User jkean@monterosatx.com
```

Show-as rule: home site `oof`, other-site-only `free`, shared dates home-status only. `transactionId` = `client_id`.

**Graph note (2026-09-15):** directory reads work (mpolo Boston / Temp; jkean Boston / Full Time). Delegated `calendarView` is **403** for both. App-only Cursor auth is not configured here. After A/B Runs, use the Workflows execution (400 / existing event) plus this verifier once calendar GET works. Do not grant extra mailbox rights just to test.

Existing mpolo / jkean stamps may still be `busy` from earlier helpers. Same `client_id` then yields **400** or idempotent success — that is the A/B pass, not a new event.

## Flow A — Stamp one holiday row (OFF)

One already-stamped mpolo row: Thanksgiving.

| Input | Value |
|---|---|
| `user_id` | `ec7a153d-c991-4c51-8d05-f681c2ddc9d2` |
| `city` | `Boston` |
| `date` | `2026-11-26` |
| `boston` | `true` |
| `basel` | `false` |
| `name_boston` | `Thanksgiving Day` |
| `name_basel` | *(blank)* |
| `client_id` | `MRT-Holiday-2026-11-26` |

If the imported helper still shows leftover fields, fill them too so the POST body is not empty:

| Leftover input | Value |
|---|---|
| `subject` | `Holiday: Thanksgiving Day` |
| `showAs` | `oof` |
| `end_date` | `2026-11-27` |

Expect: Graph **400** (existing event, often `busy` vs new `oof`) or idempotent success. Thanksgiving event count stays **1**. No extra junk events.

## Flow B — Stamp table holidays for one user (OFF)

Search Rows `date >= today` (14 remaining dates 2026-10-12 through 2027-01-03).

### Required TEMP test

| Input | Value |
|---|---|
| `upn` | `mpolo@monterosatx.com` |
| `allow_temp` | `true` |

Expect: skips / 400s on dates already stamped. No second event per `client_id`.

### Optional Full Time Boston

| Input | Value |
|---|---|
| `upn` | `jkean@monterosatx.com` |
| `allow_temp` | `false` |

No random Basel production user.

## Flow C — Stamp All Company from table

**OFF. Do not Run.**
