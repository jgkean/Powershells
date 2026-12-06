"""Build an import pack from console-export cards only.

The previous AddHolidayEvents.folder 500'd because it included synthesized
Assign If cards and a reconstructed Read User card. This pack copies:
- stampOneHolidayRow.flow (HTTP 1.0.24 POST helper)
- On Office 365 assigned event card
- now / Continue If / searchRows2 / asyncEach from tableparent-v2

No assignIf. No Read User (add in designer from the Okta catalog).
No table object. group cleared so import lands in the target folder.
"""
from __future__ import annotations

import copy
import json
from datetime import datetime, timezone
from pathlib import Path
from uuid import uuid4

ROOT = Path(r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows")
HELPER_UUID = str(uuid4())
EVENT_UUID = str(uuid4())
LIVE_TABLE = "840d222b-a65d-4b63-aa67-57ed0f3126b2"
BLAST_TABLE = "23c1a7e9-89e9-4683-a3a9-5f070f55ca7c"


def load(name: str) -> dict:
    return json.loads((ROOT / name).read_text(encoding="utf-8"))


def main() -> None:
    helper_src = load("stampOneHolidayRow.flow")
    event_src = load("OnOffice365AssignedEvent.flow")
    parent_src = load("stampHolidaysForOneUser-tableparent-v2.flow")

    helper_old = next(iter(helper_src["data"]["flos"].values()))
    helper = copy.deepcopy(helper_old)
    helper["id"] = HELPER_UUID
    helper["name"] = "Add One Holiday Event to Calendar"
    helper["description"] = (
        "LEAVE OFF. POST one all-day holiday. Inputs: user_id, subject, showAs "
        "(oof home / free other), date, end_date, client_id. Remap MRT Holiday "
        "Calendar after import. Add Date Add in designer if end_date is not passed."
    )
    helper["data"]["id"] = None
    helper["data"]["uuid"] = HELPER_UUID
    helper["data"]["name"] = helper["name"]
    helper["data"]["description"] = helper["description"]
    helper["data"]["group"] = None
    # rename comment so it does not say stamp
    for m in helper["data"]["methods"]:
        if m["node"]["key"] == "comment":
            comments = m["node"]["model"].get("comments")
            if isinstance(comments, dict):
                comments["title"] = "One holiday POST"
                comments["markdown"] = (
                    "Called by For Each. showAs is oof for home city, free for the "
                    "other city. transactionId = client_id."
                )

    parent = next(iter(parent_src["data"]["flos"].values()))
    p_methods = {m["uuid"]: m for m in parent["data"]["methods"]}
    event_flo = copy.deepcopy(next(iter(event_src["data"]["flos"].values())))
    ev_methods = event_flo["data"]["methods"]
    event_card = copy.deepcopy(ev_methods[0])

    now = copy.deepcopy(p_methods["xFgFT87nQ"])
    city_if = copy.deepcopy(p_methods["-HKAzgkruZ"])
    type_if = copy.deepcopy(p_methods["M5iW1T_5aM"])
    search = copy.deepcopy(p_methods["cXgg3aAbq"])
    each = copy.deepcopy(p_methods["feStampB2a1"])

    for inp in type_if["node"]["model"]["inputs"]["data"].values():
        if inp.get("key") == "right-operand":
            inp["value"]["data"] = "Full Time, Intern, ONSITE Contractor"
        if inp.get("key") == "message":
            inp["value"]["data"] = "userType is not Full Time, Intern, or ONSITE Contractor"

    raw_search = json.dumps(search)
    if BLAST_TABLE not in raw_search:
        raise SystemExit("blast table id missing from searchRows2")
    search = json.loads(raw_search.replace(BLAST_TABLE, LIVE_TABLE))
    for inp in search["node"]["model"]["inputs"]["data"].values():
        if inp.get("key") == "Limit":
            inp["value"]["data"] = 100

    for inp in each["node"]["model"]["inputs"]["data"].values():
        if inp.get("key") == "flo":
            inp["value"]["data"] = HELPER_UUID
            inp["value"]["type"] = "flo"

    event_flo["id"] = EVENT_UUID
    event_flo["name"] = "Add Holiday Events for One User"
    event_flo["description"] = (
        "LEAVE OFF. Office 365 assigned -> city/userType Continue If -> "
        "MRT Holidays 2026 date>=today -> For Each helper. After import: add Okta "
        "Read User, remap table + connections, Call Flow if For Each is empty, "
        "Office 365 instance 0oarjbsezUhHMbOwP5d6."
    )
    event_flo["data"]["id"] = None
    event_flo["data"]["uuid"] = EVENT_UUID
    event_flo["data"]["name"] = event_flo["name"]
    event_flo["data"]["description"] = event_flo["description"]
    event_flo["data"]["group"] = None
    event_flo["data"]["methods"] = [event_card, now, city_if, type_if, search, each]
    event_flo["data"]["orderings"] = {
        "e1": [event_card["uuid"], now["uuid"]],
        "e2": [now["uuid"], city_if["uuid"]],
        "e3": [city_if["uuid"], type_if["uuid"]],
        "e4": [type_if["uuid"], search["uuid"]],
        "e5": [search["uuid"], each["uuid"]],
    }
    preview = [
        {"module": "okta", "name": "userAddedToApplicationMembership", "kernel": False},
        {"module": "date", "name": "now", "kernel": True},
        {"module": "control", "name": "continueIf", "kernel": True},
        {"module": "control", "name": "continueIf", "kernel": True},
        {"module": "stash", "name": "searchRows2", "kernel": False},
        {"module": "list", "name": "asyncEach", "kernel": True},
    ]
    event_flo["data"]["display"] = {
        "preview": preview,
        "eventConnecterName": "User Assigned to Application",
        "isCallable": False,
        "isPublishable": False,
        "collapsedMethods": {"defaultState": "expanded", "overrides": []},
    }

    created = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.000Z")
    folder = {
        "type": "flopack",
        "version": "1.6.0",
        "created": created,
        "flags": {
            "auto-transform": True,
            "looseBooleans": True,
            "looseStrings": True,
            "looseNulls": True,
        },
        "data": {
            "flos": {EVENT_UUID: event_flo, HELPER_UUID: helper},
            "tables": {},
            "configs": {},
            "groups": {},
        },
    }
    folder["data"]["configs"].update(event_src["data"].get("configs") or {})
    folder["data"]["configs"].update(helper_src["data"].get("configs") or {})

    out_folder = ROOT / "AddHolidayEvents-safe.folder"
    out_helper = ROOT / "AddOneHolidayEventToCalendar-safe.flow"
    helper_pack = copy.deepcopy(helper_src)
    helper_pack["created"] = created
    helper_pack["data"]["flos"] = {HELPER_UUID: helper}
    helper_pack["data"]["tables"] = {}
    helper_pack["data"]["groups"] = {}
    out_folder.write_text(json.dumps(folder, separators=(",", ":")), encoding="utf-8")
    out_helper.write_text(json.dumps(helper_pack, separators=(",", ":")), encoding="utf-8")
    print("helper", HELPER_UUID)
    print("event", EVENT_UUID)
    print("wrote", out_folder)
    print("wrote", out_helper)
    print("configs", {k: v.get("name") for k, v in folder["data"]["configs"].items()})
    print("helper methods", [m["node"]["key"] for m in helper["data"]["methods"]])
    print("event methods", [m["node"]["key"] for m in event_flo["data"]["methods"]])


if __name__ == "__main__":
    main()
