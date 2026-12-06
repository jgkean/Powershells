"""Rebuild a holiday folder using ONLY cards from a flopack that already
imported in this Okta org. No HTTP API Connector, no version-bumped Okta events.
"""
from __future__ import annotations

import copy
import json
import secrets
import string
import uuid
from datetime import datetime, timezone
from pathlib import Path

ALPHABET = string.ascii_letters + string.digits + "-_"
SRC = Path(r"C:\Users\Admin-JonKean\Desktop\IntuneDeploy\identifyInactiveOktaUsers-fixed.folder")
OUT = Path(r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows")


def nid(n: int = 10) -> str:
    return "".join(secrets.choice(ALPHABET) for _ in range(n))


def clone_card(src: dict, new_uuid: str) -> dict:
    card = copy.deepcopy(src)
    card["uuid"] = new_uuid
    card["joins"] = {}
    card["pins"] = {}
    return card


def set_comment(card: dict, title: str, markdown: str) -> dict:
    card["node"]["model"]["comments"] = {"title": title, "markdown": markdown}
    card["node"]["model"]["display"] = {}
    return card


def linear_orderings(uuids: list[str]) -> dict:
    return {nid(12): [a, b] for a, b in zip(uuids, uuids[1:])}


def preview_for(methods: list[dict]) -> list[dict]:
    out = []
    for m in methods:
        addr = m.get("address", "")
        parts = addr.split(":")
        kernel = addr.startswith("root:kernel:")
        module = parts[2] if len(parts) > 2 else ""
        if "channels:http:" in addr and len(parts) > 4:
            module = parts[4]
        out.append({"module": module, "name": m.get("node", {}).get("key", ""), "kernel": kernel})
    return out


COMMENTS = [
    (
        "How to test",
        "Run this helper with upn = marco.polo@monterosatx.com and allow_temp = true.\n"
        "Do not turn on the Office 365 event flow until Marco Polo looks correct.\n"
        "Add an upn (string) and allow_temp (string) field on the Helper Flow card after import.",
    ),
    (
        "1. GET Entra user",
        "Add API Connector / Raw Request after import. Connection = Microsoft Graph "
        "(client credentials, Entra app MRT Holiday Calendar).\n\n"
        "GET https://graph.microsoft.com/v1.0/users/{upn}"
        "?$select=id,userPrincipalName,city,onPremisesExtensionAttributes\n\n"
        "Need: city and onPremisesExtensionAttributes.extensionAttribute3.",
    ),
    (
        "2. Wait for mailbox",
        "GET https://graph.microsoft.com/v1.0/users/{upn}/mailboxSettings\n"
        "200 = mailbox exists. 404 = Wait 2 minutes and retry, up to about 2 hours.",
    ),
    (
        "3. Eligibility",
        "Continue only if:\n"
        "attr3 in Full Time | Intern | ONSITE Contractor\n"
        "or (attr3 == TEMP AND allow_temp == true)  // Marco Polo test only\n"
        "AND city is Boston or Basel.\n\n"
        "Home site = that city.\n"
        "Home holiday = Busy + home name.\n"
        "Other-site holiday = Free + other name.\n"
        "2026-05-25: Boston Memorial Day / Basel Whit Monday.",
    ),
    (
        "4. Table + POST events",
        "Tables: Search Rows on MRT Holidays 2026. Keep date >= today.\n"
        "For each remaining row POST /users/{upn}/events\n"
        "isAllDay true, timeZone UTC, end = next day.\n"
        "transactionId = client_id (MRT-Holiday-yyyy-MM-dd).\n\n"
        "Example body:\n"
        "{\n"
        '  "subject": "Holiday - New Year\'s Day",\n'
        '  "isAllDay": true,\n'
        '  "showAs": "busy",\n'
        '  "transactionId": "MRT-Holiday-2026-01-01",\n'
        '  "start": { "dateTime": "2026-01-01T00:00:00.0000000", "timeZone": "UTC" },\n'
        '  "end": { "dateTime": "2026-01-02T00:00:00.0000000", "timeZone": "UTC" }\n'
        "}",
    ),
]

TRIGGER_COMMENTS = [
    (
        "Replace the first card",
        "After import, change this flow's first card from Scheduled Flow to "
        "Okta: User Assigned to Application.\n"
        "Application = Office 365. Instance = Monte Rosa Office 365.\n"
        "Then Call Flow -> Stamp holidays for one user.\n"
        "Map Okta User Alternate ID to upn. allow_temp = false.\n"
        "Keep this flow OFF until the helper works on Marco Polo.",
    ),
    (
        "Graph connection (not in this import)",
        "Create API Connector OAuth client-credentials:\n"
        "Token URL: https://login.microsoftonline.com/<tenant>/oauth2/v2.0/token\n"
        "Scope: https://graph.microsoft.com/.default\n"
        "App: MRT Holiday Calendar\n"
        "Permissions: User.Read.All, MailboxSettings.Read, Calendars.ReadWrite\n\n"
        "Import CSV rows into MRT Holidays 2026 from holidays\\mrt-holidays-2026.csv",
    ),
    (
        "Why HTTP cards were omitted",
        "Hand-built HTTP / version-mismatched Okta event cards cause a generic "
        "Server error on import. This package only uses cards from a folder that "
        "already imported in this org. Add Graph Raw Request cards in the console.",
    ),
]


def wrap_flo(
    flo_id: str,
    name: str,
    description: str,
    group_id: str,
    methods: list[dict],
    *,
    is_callable: bool,
    event_name: str,
) -> dict:
    uuids = [m["uuid"] for m in methods]
    return {
        "id": flo_id,
        "name": name,
        "description": description,
        "data": {
            "id": None,
            "uuid": flo_id,
            "display": {
                "preview": preview_for(methods),
                "eventConnecterName": event_name,
                "isCallable": is_callable,
                "isPublishable": False,
                "collapsedMethods": {"defaultState": "expanded", "overrides": []},
            },
            "tree": {
                "id": 2,
                "name": "empty",
                "description": "This flow has been build w/o a tree and uses the newer, async, Addressing module.",
            },
            "methods": methods,
            "model": {},
            "orderings": linear_orderings(uuids),
            "cron": {},
            "security_level": None,
            "log": True,
            "inheritLog": True,
            "scheduled": False,
            "group": group_id,
            "templateName": None,
            "templateFlowKey": None,
            "connector_method_meta": {"inputs": {}, "outputs": {}, "options": {}},
            "monitor_flo": False,
            "actionId": None,
            "active_version_external_id": None,
            "apiSpecMethod": None,
            "apiSpecRoute": None,
            "projectApiSpecId": None,
        },
    }


def main() -> None:
    src = json.loads(SRC.read_text(encoding="utf-8"))
    helper_src = src["data"]["flos"]["8a6ab5ed-1aab-47df-a34a-2e6df93c5ca0"]["data"]["methods"]
    trigger_src = src["data"]["flos"]["8c4ed754-d48a-4fd4-9a63-11c6a91d3441"]["data"]["methods"]

    by_key = {}
    for m in helper_src:
        by_key.setdefault(m["node"]["key"], []).append(m)
    trig_by_key = {}
    for m in trigger_src:
        trig_by_key.setdefault(m["node"]["key"], []).append(m)

    group_id = str(uuid.uuid4())
    table_id = str(uuid.uuid4())
    helper_id = str(uuid.uuid4())
    trigger_id = str(uuid.uuid4())

    h_call = clone_card(by_key["callable"][0], nid())
    # Keep Record/State inputs exactly as exported so expand-less helper still validates.
    h_now = clone_card(by_key["now"][0], nid())
    h_cif = clone_card(by_key["continueIf"][1], nid())  # the "is not empty" one

    helper_methods = [h_call, h_now, h_cif]
    comment_pool = list(by_key["comment"])
    for i, (title, md) in enumerate(COMMENTS):
        helper_methods.append(set_comment(clone_card(comment_pool[i % len(comment_pool)], nid()), title, md))

    t_call = clone_card(trig_by_key["callable"][0], nid())
    trigger_methods = [t_call]
    t_comments = list(trig_by_key["comment"])
    for i, (title, md) in enumerate(TRIGGER_COMMENTS):
        trigger_methods.append(set_comment(clone_card(t_comments[i % len(t_comments)], nid()), title, md))

    helper = wrap_flo(
        helper_id,
        "Stamp holidays for one user",
        "Helper scaffold. Add Graph Raw Request cards after import. Test marco.polo@monterosatx.com with allow_temp=true.",
        group_id,
        helper_methods,
        is_callable=True,
        event_name="Helper Flow",
    )
    trigger = wrap_flo(
        trigger_id,
        "On Office 365 assigned",
        "Leave OFF. After import, replace Scheduled Flow with Okta User Assigned to Application for Office 365, then Call Flow the stamp helper.",
        group_id,
        trigger_methods,
        is_callable=True,
        event_name="Scheduled Flow",
    )

    pack = {
        "type": "flopack",
        "version": "1.6.0",
        "created": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.000Z"),
        "flags": {
            "auto-transform": True,
            "looseBooleans": True,
            "looseStrings": True,
            "looseNulls": True,
        },
        "data": {
            "flos": {helper_id: helper, trigger_id: trigger},
            "configs": {},
            "tables": {
                table_id: {
                    "id": table_id,
                    "name": "MRT Holidays 2026",
                    "description": "Import rows from mrt-holidays-2026.csv after folder import.",
                    "data": {
                        "class": "simple",
                        "group_id": group_id,
                        "structure": [
                            {"name": "date", "type": "str", "default": None},
                            {"name": "boston", "type": "str", "default": None},
                            {"name": "basel", "type": "str", "default": None},
                            {"name": "name_boston", "type": "str", "default": None},
                            {"name": "name_basel", "type": "str", "default": None},
                            {"name": "client_id", "type": "str", "default": None},
                        ],
                    },
                }
            },
            "groups": {
                group_id: {
                    "id": group_id,
                    "data": {
                        "name": "MRT Holiday Calendar",
                        "description": "Stamp remaining Boston/Basel holidays when Office 365 is assigned.",
                        "media_uri": "",
                        "path": "",
                        "code": "ORG_SHARED",
                        "blob": {},
                    },
                }
            },
        },
    }

    OUT.mkdir(parents=True, exist_ok=True)
    folder = OUT / "MRT-Holiday-Calendar-safe.folder"
    flopack = OUT / "MRT-Holiday-Calendar-safe.flopack"
    text = json.dumps(pack, separators=(",", ":"))
    folder.write_text(text, encoding="utf-8")
    flopack.write_text(text, encoding="utf-8")
    (OUT / "MRT-Holiday-Calendar-safe.pretty.json").write_text(json.dumps(pack, indent=2), encoding="utf-8")
    print(folder)
    print("bytes", folder.stat().st_size)
    print("helper cards", [m["node"]["data"]["name"] for m in helper_methods])
    print("trigger cards", [m["node"]["data"]["name"] for m in trigger_methods])


if __name__ == "__main__":
    main()
