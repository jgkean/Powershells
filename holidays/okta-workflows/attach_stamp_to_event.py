"""Attach the working Boston-by-id stamp chain to the org-exported event.

UPN comes from Okta User Alternate ID. allow_temp is hardcoded false.
TEMP is removed from the eligibility whitelist. New flo ids so import
does not collide with the live OFF event.
"""
from __future__ import annotations

import copy
import json
import secrets
import string
import uuid
from pathlib import Path

EVENT_SRC = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\OnOffice365AssignedEvent.flow"
)
STAMP_SRC = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\stampHolidaysForOneUser-remaining-mailboxid.flow"
)
OUT = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\OnOffice365AssignedEvent-stamp.flow"
)

ALPHABET = string.ascii_letters + string.digits + "-_"
STAMP_HELPER = "LZvRubffwn"
UPN_OUT = "s9KL7YKlX"
ALLOW_OUT = "HIjPX0K_c"
GET_ID_SRC = "5DDPqb0TI"
EVENT_OKTA_USER_OUT = "w39gDUhhvWx"
EVENT_CALLABLE = "KlUTEkVYPx"

ELIGIBLE_NO_TEMP = (
    "Full Time|,Full Time|true,Full Time|True,Full Time|TRUE,Full Time|false,Full Time|False,"
    "Intern|,Intern|true,Intern|True,Intern|TRUE,Intern|false,Intern|False,"
    "ONSITE Contractor|,ONSITE Contractor|true,ONSITE Contractor|True,ONSITE Contractor|TRUE,"
    "ONSITE Contractor|false,ONSITE Contractor|False"
)


def nid(n: int = 10) -> str:
    return "".join(secrets.choice(ALPHABET) for _ in range(n))


def main() -> None:
    event = json.loads(EVENT_SRC.read_text(encoding="utf-8"))
    stamp = json.loads(STAMP_SRC.read_text(encoding="utf-8"))

    old_event_id = next(iter(event["data"]["flos"]))
    event_flo = event["data"]["flos"].pop(old_event_id)
    new_event_id = str(uuid.uuid4())
    event_flo["id"] = new_event_id
    event_flo["data"]["uuid"] = new_event_id
    event_flo["name"] = "On Office 365 assigned stamp"
    event_flo["description"] = (
        "Office 365 assignment trigger plus remaining Boston stamp. "
        "UPN = Okta User Alternate ID. allow_temp=false. Leave OFF."
    )
    event["data"]["flos"][new_event_id] = event_flo

    each = next(m for m in event_flo["data"]["methods"] if m["node"]["key"] == "asyncEach")
    helper = each["node"]["model"]["inputs"]["data"]["YFHFu99ngL"]["value"]["data"]
    new_helper_id = str(uuid.uuid4())
    helper["id"] = new_helper_id
    helper["uuid"] = new_helper_id

    stamp_flo = next(iter(stamp["data"]["flos"].values()))
    stamp_methods = stamp_flo["data"]["methods"]
    stamp_by = {m["uuid"]: m for m in stamp_methods}
    get_src = stamp_by[GET_ID_SRC]

    get_upn = copy.deepcopy(get_src)
    get_upn_uuid = nid()
    get_upn["uuid"] = get_upn_uuid
    get_upn["joins"] = {}
    get_upn["branches"] = {}
    get_upn["pins"] = {}
    for inp in get_upn["node"]["model"]["inputs"]["data"].values():
        if inp.get("key") == "path":
            inp["value"]["data"] = "Alternate ID"
        elif inp.get("key") == "object":
            inp["value"]["data"] = {}
    get_upn_out = next(iter(get_upn["node"]["model"]["outputs"]["data"].values()))
    get_upn_out_id = nid()
    get_upn_out["id"] = get_upn_out_id

    allow_compose = None
    for m in stamp_methods:
        if m["node"]["key"] == "compose" and m["uuid"] == "aClwnsrrav":
            continue
        if m["node"]["key"] == "compose":
            allow_compose = copy.deepcopy(m)
            break
    if allow_compose is None:
        raise SystemExit("no compose card to clone for allow_temp=false")

    allow_uuid = nid()
    allow_compose["uuid"] = allow_uuid
    allow_compose["joins"] = {}
    allow_compose["branches"] = {}
    allow_compose["pins"] = {}
    for inp in allow_compose["node"]["model"]["inputs"]["data"].values():
        if inp.get("key") == "_text_":
            inp["id"] = nid()
            inp["value"]["data"] = "false"
        else:
            inp["id"] = nid()
            inp["value"]["data"] = ""
    allow_out = next(iter(allow_compose["node"]["model"]["outputs"]["data"].values()))
    allow_out_id = nid()
    allow_out["id"] = allow_out_id

    helper_pins = stamp_by[STAMP_HELPER].get("pins") or {}
    get_upn["pins"][get_upn_out_id] = copy.deepcopy(helper_pins.get(UPN_OUT) or {})
    allow_compose["pins"][allow_out_id] = copy.deepcopy(helper_pins.get(ALLOW_OUT) or {})

    callable_card = next(m for m in helper["methods"] if m["uuid"] == EVENT_CALLABLE)
    callable_card.setdefault("pins", {})
    obj_in = next(
        i["id"]
        for i in get_upn["node"]["model"]["inputs"]["data"].values()
        if i.get("key") == "object"
    )
    callable_card["pins"][EVENT_OKTA_USER_OUT] = {
        get_upn_uuid: [{"input": obj_in, "transform": None}]
    }

    extra = []
    for m in stamp_methods:
        if m["uuid"] == STAMP_HELPER:
            continue
        card = copy.deepcopy(m)
        extra.append(card)
        if card["uuid"] == "Dhhm3dsox8":
            for inp in card["node"]["model"]["inputs"]["data"].values():
                if inp.get("key") == "right-operand":
                    inp["value"]["data"] = ELIGIBLE_NO_TEMP

    helper["methods"] = [callable_card, get_upn, allow_compose, *extra]
    helper["name"] = "Stamp holidays from assignment"
    helper["orderings"] = copy.deepcopy(stamp_flo["data"].get("orderings") or {})
    helper["orderings"][nid()] = [EVENT_CALLABLE, get_upn_uuid]
    helper["orderings"][nid()] = [EVENT_CALLABLE, allow_uuid]
    helper["orderings"][nid()] = [get_upn_uuid, extra[0]["uuid"]]

    event["created"] = "2026-09-15T22:30:00.000Z"
    OUT.write_text(json.dumps(event, indent=2), encoding="utf-8")
    print("wrote", OUT)
    print("event", new_event_id)
    print("helper", new_helper_id, "cards", len(helper["methods"]))


if __name__ == "__main__":
    main()
