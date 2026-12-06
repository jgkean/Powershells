"""Merge proven Okta Read User into Add Holiday Events for One User.

Copies the designer-owned Read User card (address 1.0.729:readUser) into the
event skeleton, pins city/userType/login, and sets For Each flo to the in-pack
helper UUID. Writes an updated event .flow and a two-flow folder pack.
Does not include a table. Does not touch live floIds.
"""
from __future__ import annotations

import json
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows")
HELPER_UUID = "a1d90c4e-6b27-4f13-8e5a-2c7b9f04d831"
EVENT_UUID = "98e7da21-5165-4f25-840e-848d2a54e2b4"
OKTA_STUB = "1fdf9339-9cd1-4339-92ba-f88878a523a5"


def main() -> None:
    event_pack = json.loads((ROOT / "AddHolidayEventsForOneUser.flow").read_text(encoding="utf-8"))
    helper_pack = json.loads((ROOT / "AddOneHolidayEventToCalendar.flow").read_text(encoding="utf-8"))
    read_user = json.loads((ROOT / "readUser-method.json").read_text(encoding="utf-8"))

    flo = event_pack["data"]["flos"][EVENT_UUID]
    methods = flo["data"]["methods"]
    keys = [m["node"]["key"] for m in methods]
    if "readUser" in keys:
        methods[:] = [m for m in methods if m["node"]["key"] != "readUser"]

    comment_i = next(i for i, m in enumerate(methods) if m["node"]["key"] == "comment")
    methods.insert(comment_i + 1, read_user)

    read_user["node"]["model"]["config"] = OKTA_STUB

    orderings = {
        "330eb1815e": ["Uaf9jVVRw", "xPln-TKSMK"],
        "ru1insert01": ["xPln-TKSMK", "u-aAB0kFl"],
        "ef1e20a498": ["u-aAB0kFl", "-HKAzgkruZ"],
        "dff84437d4": ["-HKAzgkruZ", "M5iW1T_5aM"],
        "133f809ec3": ["M5iW1T_5aM", "xFgFT87nQ"],
        "45a4ceca41": ["xFgFT87nQ", "cXgg3aAbq"],
        "6ba2902b76": ["cXgg3aAbq", "feStampB2a1"],
    }
    flo["data"]["orderings"] = orderings

    async_each = next(m for m in methods if m["node"]["key"] == "asyncEach")
    for inp in async_each["node"]["model"]["inputs"]["data"].values():
        if inp.get("key") == "flo":
            inp["value"]["data"] = HELPER_UUID
            inp["value"]["type"] = "flo"
            inp["value"]["collection"] = False

    desc = (
        "LEAVE OFF. Office 365 assigned -> Okta Read User (city, userType, login) "
        "-> remaining MRT Holidays 2026 rows -> For Each Add One Holiday Event. "
        "After import: remap Okta + MRT Holiday Calendar 171697, Office 365 instance "
        "0oarjbsezUhHMbOwP5d6, Date Add for exclusive end, drag event Okta User.ID "
        "into Read User."
    )
    flo["name"] = "Add Holiday Events for One User"
    flo["description"] = desc
    flo["data"]["name"] = flo["name"]
    flo["data"]["description"] = desc
    event_pack["created"] = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.000Z")

    (ROOT / "AddHolidayEventsForOneUser.flow").write_text(
        json.dumps(event_pack, separators=(",", ":")), encoding="utf-8"
    )

    folder = {
        "type": "flopack",
        "version": "1.6.0",
        "created": event_pack["created"],
        "flags": event_pack["flags"],
        "data": {
            "flos": {},
            "tables": {},
            "configs": {},
            "groups": {},
        },
    }
    folder["data"]["flos"][EVENT_UUID] = flo
    folder["data"]["flos"][HELPER_UUID] = helper_pack["data"]["flos"][HELPER_UUID]
    folder["data"]["configs"].update(event_pack["data"].get("configs") or {})
    folder["data"]["configs"].update(helper_pack["data"].get("configs") or {})
    (ROOT / "AddHolidayEvents.folder").write_text(
        json.dumps(folder, separators=(",", ":")), encoding="utf-8"
    )

    print("event methods", [m["node"]["key"] for m in methods])
    print("flo data", HELPER_UUID)
    print("wrote", ROOT / "AddHolidayEventsForOneUser.flow")
    print("wrote", ROOT / "AddHolidayEvents.folder")
    print("configs", {k: v.get("name") for k, v in folder["data"]["configs"].items()})


if __name__ == "__main__":
    main()
