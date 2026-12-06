"""Build Stamp table holidays for one user v2 flopack from the live Flow B export.

Adds For Each - Ignore Errors -> Stamp one holiday row (471446), maps list=Rows,
user_id/city from Gets, row fields from the Search Rows item schema.
Does not recreate the holidays table. Does not touch live Org Holiday Calendar flows.
"""
from __future__ import annotations

import json
from pathlib import Path

CDP = Path(
    r"C:\Users\Admin-Example\.cursor\browser-logs"
    r"\cdp-response-Runtime.evaluate-2026-09-16T02-40-41-338Z.json"
)
OUT = Path(
    r"C:\Scripts\Powershells\holidays\okta-workflows"
    r"\stampHolidaysForOneUser-tableparent-v2.flow"
)

FLOW_A = 471446
TABLE = "23c1a7e9-89e9-4683-a3a9-5f070f55ca7c"
NEW_UUID = "c8f4a1e2-7b93-4d6a-a210-5e9c3b8f1d47"
FE_UUID = "feStampB2a1"

# Live card ids from the exported Flow B
SEARCH_UUID = "cXgg3aAbq"
ROWS_OUT = "URshK1bp0x"
GET_ID_UUID = "0FopWNJeb-m"
GET_ID_OUT = "ZXMB_oQYfHZ"
GET_CITY_UUID = "6LjIG-PqTZP"
GET_CITY_OUT = "7U0f5mNksRV"
NOW_UUID = "xFgFT87nQ"
NOW_DATE = "VHaF51bOCV"
WHERE_IN = "qWJDd3o9ug"

# For Each helper inputs (same keys Flow A already exposes)
LIST_IN = "qtOVgiRN6U"
FLO_IN = "8wHPzT5G7F"
CONC_IN = "GEGJ_I6bAG"
FIELD_IDS = {
    "user_id": "z2cKudENl",
    "subject": "7iRQMsCoII",
    "showAs": "hZgbHAC0H5",
    "date": "wBdKIpnGQ9",
    "end_date": "LVR9rGTNUl",
    "client_id": "2lekXtSVS7",
    "city": "RkJbokAPCC",
    "boston": "wlNzIKzb3A",
    "basel": "QLD1kLkfJ_",
    "name_boston": "7HwfxytKLA",
    "name_basel": "ftH_w9v-FH",
}
ROW_FIELDS = ("date", "boston", "basel", "name_boston", "name_basel", "client_id")
ROW_TYPE = {
    "date": {"type": "string", "collection": False, "displayname": None},
    "boston": {"type": "string", "collection": False, "displayname": None},
    "basel": {"type": "string", "collection": False, "displayname": None},
    "name_boston": {"type": "string", "collection": False, "displayname": None},
    "name_basel": {"type": "string", "collection": False, "displayname": None},
    "client_id": {"type": "string", "collection": False, "displayname": None},
    "Row ID": {"type": "string", "collection": False, "displayname": None},
    "Created": {"type": "Date", "collection": False, "displayname": None},
    "Updated": {"type": "Date", "collection": False, "displayname": None},
}


def helper_field(fid: str, key: str, index: int, path: str | None) -> dict:
    proxy = {"dynamic": bool(path), "path": path, "dest": {"key": key, "group": None}}
    return {
        "id": fid,
        "group": None,
        "key": key,
        "value": {
            "error": False,
            "proxy": proxy,
            "check": False,
            "type": "string",
            "collection": False,
            "data": "",
            "available": [],
        },
        "required": False,
        "ref": False,
        "metadata": {"index": index, "custom": True},
        "flags": "d",
    }


def for_each_card() -> dict:
    inputs = {
        LIST_IN: {
            "id": LIST_IN,
            "group": None,
            "key": "list",
            "value": {
                "type": ROW_TYPE,
                "collection": True,
                "data": None,
                "available": ["*"],
            },
            "required": True,
            "ref": False,
            "metadata": {"index": 0},
            "flags": "d",
        },
        FLO_IN: {
            "id": FLO_IN,
            "group": None,
            "key": "flo",
            "value": {
                "type": "flo",
                "collection": False,
                "data": FLOW_A,
                "available": [],
                "error": False,
            },
            "required": True,
            "ref": False,
            "metadata": {"displayname": "Helper Flow", "index": 1},
            "flags": "d",
        },
        CONC_IN: {
            "id": CONC_IN,
            "group": None,
            "key": "concurrency",
            "value": {"type": "number", "collection": False, "data": 1},
            "required": True,
            "ref": False,
            "metadata": {"max": 200, "min": 1, "index": 2},
            "flags": "d",
        },
    }
    # indexes 4+ match the live designer after helper pick
    order = [
        "user_id",
        "subject",
        "showAs",
        "date",
        "end_date",
        "client_id",
        "city",
        "boston",
        "basel",
        "name_boston",
        "name_basel",
    ]
    for i, key in enumerate(order, start=4):
        path = key if key in ROW_FIELDS else None
        inputs[FIELD_IDS[key]] = helper_field(FIELD_IDS[key], key, i, path)

    return {
        "joins": {},
        "address": "root:kernel:list:0.0.1:asyncEach",
        "parents": {
            "version": {
                "address": "root:kernel:list:0.0.1",
                "key": "0.0.1",
                "data": {"name": "0.0.1"},
            },
            "channel": {
                "address": "root:kernel:list",
                "key": "list",
                "data": {"name": "list"},
            },
        },
        "uuid": FE_UUID,
        "branches": {},
        "node": {
            "key": "asyncEach",
            "data": {"name": "For Each - Ignore Errors"},
            "model": {
                "type": "method",
                "_v": 2,
                "key": "asyncEach",
                "executable": False,
                "displayed": True,
                "async": True,
                "cooperative": True,
                "mirrored": False,
                "inlined": False,
                "dependencies": [],
                "timeout": 300000,
                "idempotent": False,
                "monitor": False,
                "webhook": False,
                "webhookList": False,
                "webhookConditions": False,
                "mobile": False,
                "hooks": {},
                "policy": {"error": {"type": "finish"}},
                "metadata": {
                    "id": None,
                    "name": "For Each - Ignore Errors",
                    "description": (
                        "Process items in a list by calling a Flow for each item, "
                        "continuing through all items in the list even if one of them "
                        "causes an error in the helper Flow (aka For Each Async)."
                    ),
                },
                "meta": {},
                "config": None,
                "partnerChannelKeys": None,
                "inputs": {
                    "extensible": False,
                    "rules": {"list": {"types": ["*"], "collection": True}},
                    "groupRules": {
                        "context": {
                            "type": "object",
                            "reserved": {"index": "number"},
                            "extensible": True,
                        }
                    },
                    "data": inputs,
                },
                "outputs": {"extensible": False, "data": {}},
                "runtime": {},
            },
        },
        "pins": {},
    }


def main() -> None:
    raw = json.loads(CDP.read_text(encoding="utf-8"))
    flo = json.loads(raw["result"]["value"])

    search = next(m for m in flo["methods"] if m["uuid"] == SEARCH_UUID)
    stash = search["node"]["model"]["inputs"]["data"]["Ga92VuOinc"]["value"]["data"]
    if stash != TABLE:
        raise SystemExit(f"Search Rows table is {stash}, expected blast table {TABLE}")

    # date >= Now: condition object plus pin from Now.date onto the Where Expression.
    search["node"]["model"]["inputs"]["data"][WHERE_IN]["value"]["data"] = {
        "combinator": "and",
        "rules": [{"field": "date", "operator": ">=", "value": ""}],
    }
    search["pins"] = search.get("pins") or {}
    search["pins"][ROWS_OUT] = {FE_UUID: [{"input": LIST_IN, "transform": None}]}
    now_card = next(m for m in flo["methods"] if m["uuid"] == NOW_UUID)
    now_card["pins"] = now_card.get("pins") or {}
    now_card["pins"][NOW_DATE] = {
        SEARCH_UUID: [{"input": WHERE_IN, "transform": None}]
    }

    get_id = next(m for m in flo["methods"] if m["uuid"] == GET_ID_UUID)
    get_id["pins"][GET_ID_OUT][FE_UUID] = [
        {"input": FIELD_IDS["user_id"], "transform": None}
    ]
    get_city = next(m for m in flo["methods"] if m["uuid"] == GET_CITY_UUID)
    get_city["pins"][GET_CITY_OUT][FE_UUID] = [
        {"input": FIELD_IDS["city"], "transform": None}
    ]

    flo["methods"].append(for_each_card())
    flo["orderings"]["ordFeB2v1"] = [SEARCH_UUID, FE_UUID]
    flo["id"] = None
    flo["uuid"] = NEW_UUID
    flo["name"] = "Stamp table holidays for one user"
    flo["description"] = (
        "v2 import: eligibility + Search Rows on Org Holidays 2026 Blast "
        "(date>=today) + For Each Ignore Errors -> Stamp one holiday row. "
        "Test user.test@example.com allow_temp=true then admin.test@example.com false. Leave OFF."
    )
    flo.pop("org_id", None)

    preview = flo.setdefault("display", {}).setdefault("preview", [])
    preview.append({"module": "list", "name": "asyncEach", "kernel": True})

    pack = {
        "type": "flopack",
        "version": "1.6.0",
        "created": "2026-09-16T02:42:00.000Z",
        "flags": {
            "auto-transform": True,
            "looseBooleans": True,
            "looseStrings": True,
            "looseNulls": True,
        },
        "data": {
            "flos": {
                NEW_UUID: {
                    "id": NEW_UUID,
                    "name": flo["name"],
                    "description": flo["description"],
                    "data": flo,
                }
            },
            "configs": {},
            "tables": {},
            "groups": {},
        },
    }
    OUT.write_text(json.dumps(pack, separators=(",", ":")), encoding="utf-8")
    print(f"wrote {OUT} bytes={OUT.stat().st_size} methods={len(flo['methods'])}")


if __name__ == "__main__":
    main()
