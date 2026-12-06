"""Office 365 assigned trigger folder. Two flows: Boston and Basel. allow_temp=false."""
from __future__ import annotations

import copy
import csv
import json
import secrets
import string
import uuid
from datetime import date, timedelta
from pathlib import Path

MAILBOXID = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\stampHolidaysForOneUser-remaining-mailboxid.flow"
)
EVENT_SRC = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\MRT-Holiday-Calendar.folder"
)
CSV_PATH = Path(r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\mrt-holidays-2026.csv")
OUT = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\MRT-Holiday-Calendar-trigger.folder"
)
ALPHABET = string.ascii_letters + string.digits + "-_"
TODAY = date(2026, 9, 15)
HELPER = "LZvRubffwn"
UPN_OUT = "s9KL7YKlX"
ALLOW_OUT = "HIjPX0K_c"
BOSTON_IF = "w-iDb90yJi"
GET_SRC = "5DDPqb0TI"
COMPOSE_SRC = "kqXH0_OVC"
GROUP = "9a93b82d-b43a-4b08-9d9f-07e050822ee0"


def nid(n: int = 10) -> str:
    return "".join(secrets.choice(ALPHABET) for _ in range(n))


def remaining() -> list[dict]:
    rows = []
    with CSV_PATH.open(encoding="utf-8-sig", newline="") as fh:
        for rec in csv.DictReader(fh):
            d = date.fromisoformat(rec["date"])
            if d <= TODAY:
                continue
            if rec["boston"].lower() == "true" or rec["basel"].lower() == "true":
                rows.append(rec)
    return rows


def basel_json(rec: dict) -> str:
    basel = rec["basel"].lower() == "true"
    name = rec["name_basel"] if basel else rec["name_boston"]
    show = "oof" if basel else "free"
    start = date.fromisoformat(rec["date"])
    end = start + timedelta(days=1)
    payload = {
        "subject": f"Holiday: {name}",
        "isAllDay": True,
        "showAs": show,
        "transactionId": rec["client_id"],
        "start": {
            "dateTime": f"{start.isoformat()}T00:00:00.0000000",
            "timeZone": "UTC",
        },
        "end": {
            "dateTime": f"{end.isoformat()}T00:00:00.0000000",
            "timeZone": "UTC",
        },
    }
    return json.dumps(payload, indent=2)


def new_ids(card: dict) -> dict:
    card = copy.deepcopy(card)
    card["uuid"] = nid()
    card["joins"] = {}
    card["pins"] = {}
    card["branches"] = {}
    return card


def retarget_pins(methods: list[dict], old_src: str, old_out: str, new_src: str, new_out: str) -> None:
    by = {m["uuid"]: m for m in methods}
    src = by.get(old_src)
    if not src:
        return
    dests = (src.get("pins") or {}).get(old_out) or {}
    new = by[new_src]
    for dest_uuid, links in dests.items():
        if dest_uuid not in by:
            continue
        for link in links:
            new.setdefault("pins", {}).setdefault(new_out, {}).setdefault(dest_uuid, []).append(
                {"input": link["input"], "transform": None}
            )


def build_one(kind: str, event_card: dict, okta_cfg: dict, graph_cfg: dict) -> dict:
    pack = json.loads(MAILBOXID.read_text(encoding="utf-8"))
    old_id = next(iter(pack["data"]["flos"]))
    flo = pack["data"]["flos"][old_id]
    methods = flo["data"]["methods"]
    by = {m["uuid"]: m for m in methods}
    helper = by[HELPER]

    event = copy.deepcopy(event_card)
    event["uuid"] = nid()
    event["joins"] = {}
    event["pins"] = {}
    event["node"]["model"]["config"] = okta_cfg["id"]
    event_list = next(
        v["id"]
        for v in event["node"]["model"]["outputs"]["data"].values()
        if v.get("key") == "collection"
    )

    get_upn = copy.deepcopy(by[GET_SRC])
    get_upn["uuid"] = nid()
    get_upn["joins"] = {}
    get_upn["pins"] = {}
    gins = {}
    obj_id = path_id = None
    for old in get_upn["node"]["model"]["inputs"]["data"].values():
        new = copy.deepcopy(old)
        new["id"] = nid()
        gins[new["id"]] = new
        if new["key"] == "object":
            obj_id = new["id"]
        elif new["key"] == "path":
            path_id = new["id"]
            new["value"]["data"] = "0.Output.Okta User.Alternate ID"
    get_upn["node"]["model"]["inputs"]["data"] = gins
    gout = copy.deepcopy(next(iter(get_upn["node"]["model"]["outputs"]["data"].values())))
    gout["id"] = nid()
    gout["_used"] = True
    get_upn["node"]["model"]["outputs"]["data"] = {gout["id"]: gout}
    event.setdefault("pins", {})[event_list] = {
        get_upn["uuid"]: [{"input": obj_id, "transform": None}]
    }

    false_compose = copy.deepcopy(by[COMPOSE_SRC])
    false_compose["uuid"] = nid()
    false_compose["joins"] = {}
    false_compose["pins"] = {}
    text_in = next(
        v
        for v in false_compose["node"]["model"]["inputs"]["data"].values()
        if v["key"] == "_text_"
    )
    text_in = copy.deepcopy(text_in)
    text_in["id"] = nid()
    text_in["value"]["data"] = "false"
    false_compose["node"]["model"]["inputs"]["data"] = {text_in["id"]: text_in}
    fout = copy.deepcopy(next(iter(false_compose["node"]["model"]["outputs"]["data"].values())))
    fout["id"] = nid()
    fout["_used"] = True
    false_compose["node"]["model"]["outputs"]["data"] = {fout["id"]: fout}

    methods.extend([get_upn, false_compose])
    retarget_pins(methods, HELPER, UPN_OUT, get_upn["uuid"], gout["id"])
    retarget_pins(methods, HELPER, ALLOW_OUT, false_compose["uuid"], fout["id"])

    methods = [event] + [m for m in methods if m["uuid"] != HELPER]
    by = {m["uuid"]: m for m in methods}

    if kind == "basel":
        rows = remaining()
        bodies = []
        for m in methods:
            if m["uuid"] == BOSTON_IF:
                for inp in m["node"]["model"]["inputs"]["data"].values():
                    if inp["key"] == "operator":
                        inp["value"]["data"] = "=="
                    elif inp["key"] == "right-operand":
                        inp["value"]["data"] = "Basel"
                    elif inp["key"] == "message":
                        inp["value"]["data"] = "city is not Basel"
            if m["node"]["model"]["key"] != "compose":
                continue
            text_in = next(
                (
                    v
                    for v in m["node"]["model"]["inputs"]["data"].values()
                    if v["key"] == "_text_"
                ),
                None,
            )
            if text_in and '"transactionId"' in (text_in["value"].get("data") or ""):
                bodies.append(text_in)
        if len(bodies) != len(rows):
            raise SystemExit(f"basel bodies {len(bodies)} != {len(rows)}")
        for inp, rec in zip(bodies, rows):
            inp["value"]["data"] = basel_json(rec)

    orderings = flo["data"]["orderings"]
    for key, pair in list(orderings.items()):
        if pair[0] == HELPER:
            del orderings[key]
    orderings[nid(12)] = [event["uuid"], get_upn["uuid"]]
    orderings[nid(12)] = [get_upn["uuid"], false_compose["uuid"]]
    # original Helper -> Now
    now_uuid = "ZqSfaRTMNG"
    orderings[nid(12)] = [false_compose["uuid"], now_uuid]

    flo_id = str(uuid.uuid4())
    flo["id"] = flo_id
    flo["data"]["uuid"] = flo_id
    flo["data"]["id"] = None
    flo["data"]["methods"] = methods
    flo["data"]["orderings"] = orderings
    flo["data"]["group"] = GROUP
    flo["data"]["scheduled"] = False
    flo["data"]["active_version_external_id"] = None
    flo["data"]["display"]["eventConnecterName"] = "User Assigned to Application"
    flo["data"]["display"]["isCallable"] = False
    flo["data"]["display"]["preview"] = [
        {"module": "1.0.722", "name": "userAddedToApplicationMembership", "kernel": False},
        {"module": "object", "name": "get", "kernel": True},
        {"module": "string", "name": "compose", "kernel": True},
        {"module": "date", "name": "now", "kernel": True},
        {"module": "control", "name": "continueIf", "kernel": True},
        {"module": "httpfunctions", "name": "raw", "kernel": False},
    ]
    if kind == "boston":
        flo["name"] = "On Office 365 assigned (Boston)"
        flo["description"] = (
            "LEAVE OFF. Fires on User Assigned to Application. allow_temp=false. "
            "Stamps remaining Boston holidays when city is Boston. "
            "After import: Okta connection on the event card, choose Office 365, "
            "MRT Holiday Calendar on every Raw Request."
        )
    else:
        flo["name"] = "On Office 365 assigned (Basel)"
        flo["description"] = (
            "LEAVE OFF. Fires on User Assigned to Application. allow_temp=false. "
            "Stamps remaining Basel holidays when city is Basel "
            "(Boston-only dates Free, shared dates Busy). Official transactionId values."
        )
    return flo


def main() -> None:
    evpack = json.loads(EVENT_SRC.read_text(encoding="utf-8"))
    event_card = None
    for flo in evpack["data"]["flos"].values():
        for m in flo["data"]["methods"]:
            if m["node"]["model"]["key"] == "userAddedToApplicationMembership":
                event_card = m
                break
    if not event_card:
        raise SystemExit("event card missing")
    okta_cfg = evpack["data"]["configs"]["34b6ada4-efcb-4987-bd9f-28c0e29e8713"]
    graph_cfg = {
        "id": "513ccb34-de21-415b-af32-9aa0ae67ef6e",
        "name": "MRT Holiday Calendar",
        "module": "httpfunctions",
        "data": None,
    }
    boston = build_one("boston", event_card, okta_cfg, graph_cfg)
    basel = build_one("basel", event_card, okta_cfg, graph_cfg)
    out = {
        "type": "flopack",
        "version": "1.6.0",
        "created": "2026-09-15T22:16:00.000Z",
        "flags": {
            "auto-transform": True,
            "looseBooleans": True,
            "looseStrings": True,
            "looseNulls": True,
        },
        "data": {
            "flos": {boston["id"]: boston, basel["id"]: basel},
            "configs": {okta_cfg["id"]: okta_cfg, graph_cfg["id"]: graph_cfg},
            "tables": {},
            "groups": {
                GROUP: {
                    "id": GROUP,
                    "data": {
                        "name": "MRT Holiday Calendar",
                        "description": "Office 365 assigned holiday stamp. Keep trigger flows OFF until approved.",
                        "media_uri": "",
                    },
                }
            },
        },
    }
    OUT.write_text(json.dumps(out, separators=(",", ":")), encoding="utf-8")
    print("wrote", OUT)
    print("boston", boston["id"], boston["name"], len(boston["data"]["methods"]))
    print("basel", basel["id"], basel["name"], len(basel["data"]["methods"]))


if __name__ == "__main__":
    main()
