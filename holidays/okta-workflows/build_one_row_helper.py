"""Standalone helper: POST one holiday event. Inputs are already-resolved fields."""
from __future__ import annotations

import copy
import json
import secrets
import string
import uuid
from pathlib import Path

SRC = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\stampHolidaysForOneUser-remaining-mailboxid.flow"
)
OUT = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\stampOneHolidayRow.flow"
)
ALPHABET = string.ascii_letters + string.digits + "-_"

INPUTS = [
    "user_id",
    "subject",
    "showAs",
    "date",
    "end_date",
    "client_id",
]


def nid(n: int = 10) -> str:
    return "".join(secrets.choice(ALPHABET) for _ in range(n))


def comment_card(title: str, markdown: str) -> dict:
    return {
        "joins": {},
        "address": "root:kernel:control:0.0.1:comment",
        "parents": {
            "version": {
                "address": "root:kernel:control:0.0.1",
                "key": "0.0.1",
                "data": {"name": "0.0.1"},
            },
            "channel": {
                "address": "root:kernel:control",
                "key": "control",
                "data": {"name": "control"},
            },
        },
        "uuid": nid(),
        "branches": {},
        "node": {
            "key": "comment",
            "data": {"name": "Comment"},
            "model": {
                "type": "method",
                "_v": 2,
                "key": "comment",
                "executable": False,
                "displayed": True,
                "async": False,
                "cooperative": False,
                "mirrored": False,
                "inlined": False,
                "dependencies": [],
                "timeout": 90000,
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
                    "name": "Comment",
                    "description": "Leave a comment.",
                },
                "meta": {},
                "config": None,
                "partnerChannelKeys": None,
                "inputs": {"extensible": False, "data": {}},
                "outputs": {"extensible": False, "data": {}},
                "runtime": {},
                "display": {},
                "comments": {"title": title, "markdown": markdown},
            },
        },
        "pins": {},
    }


def clone_continue_if(src: dict, message: str) -> dict:
    card = copy.deepcopy(src)
    card["uuid"] = nid()
    card["joins"] = {}
    card["pins"] = {}
    card["branches"] = {}
    rebuilt = {}
    left_id = None
    for old in card["node"]["model"]["inputs"]["data"].values():
        new = copy.deepcopy(old)
        new["id"] = nid()
        rebuilt[new["id"]] = new
        if new["key"] == "left-operand":
            left_id = new["id"]
            new["value"]["data"] = ""
        elif new["key"] == "operator":
            new["value"]["data"] = "is not empty"
        elif new["key"] == "right-operand":
            new["value"]["data"] = ""
        elif new["key"] == "message":
            new["value"]["data"] = message
    card["node"]["model"]["inputs"]["data"] = rebuilt
    out = next(iter(card["node"]["model"]["outputs"]["data"].values()))
    out["id"] = nid()
    card["node"]["model"]["outputs"]["data"] = {out["id"]: out}
    card["_left"] = left_id
    return card


def clone_compose(src: dict, text: str, chips: list[str]) -> dict:
    card = copy.deepcopy(src)
    card["uuid"] = nid()
    card["joins"] = {}
    card["pins"] = {}
    card["branches"] = {}
    text_in = next(
        v
        for v in card["node"]["model"]["inputs"]["data"].values()
        if v["key"] == "_text_"
    )
    text_in = copy.deepcopy(text_in)
    text_in["id"] = nid()
    text_in["value"]["data"] = text
    data = {text_in["id"]: text_in}
    chip_ids = []
    for i, chip_key in enumerate(chips, start=1):
        chip = {
            "id": nid(),
            "group": None,
            "key": chip_key,
            "value": {
                "error": False,
                "proxy": False,
                "check": False,
                "type": "string",
                "collection": False,
                "data": "",
                "available": ["string"],
            },
            "required": False,
            "ref": False,
            "metadata": {"index": i},
            "flags": "d",
        }
        data[chip["id"]] = chip
        chip_ids.append(chip["id"])
    card["node"]["model"]["inputs"]["data"] = data
    out = copy.deepcopy(next(iter(card["node"]["model"]["outputs"]["data"].values())))
    out["id"] = nid()
    out["_used"] = True
    card["node"]["model"]["outputs"]["data"] = {out["id"]: out}
    card["_chips"] = chip_ids
    card["_out"] = out["id"]
    return card


def clone_raw_post(src: dict) -> dict:
    card = copy.deepcopy(src)
    card["uuid"] = nid()
    card["joins"] = {}
    card["pins"] = {}
    card["branches"] = {}
    rebuilt = {}
    url_id = body_id = None
    for old in card["node"]["model"]["inputs"]["data"].values():
        new = copy.deepcopy(old)
        new["id"] = nid()
        rebuilt[new["id"]] = new
        if new["key"] == "URL":
            url_id = new["id"]
            new["value"]["data"] = ""
        elif new["key"] == "Method":
            new["value"]["data"] = "POST"
        elif new["key"] == "Query":
            new["value"]["type"] = "object"
            new["value"]["data"] = {}
        elif new["key"] == "Headers":
            new["value"]["type"] = "object"
            new["value"]["data"] = {"Content-Type": "application/json"}
        elif new["key"] == "Body":
            body_id = new["id"]
            new["value"]["data"] = ""
    card["node"]["model"]["inputs"]["data"] = rebuilt
    out_rebuilt = {}
    for old in card["node"]["model"]["outputs"]["data"].values():
        new = copy.deepcopy(old)
        new["id"] = nid()
        new.pop("_used", None)
        out_rebuilt[new["id"]] = new
    card["node"]["model"]["outputs"]["data"] = out_rebuilt
    card["_url"] = url_id
    card["_body"] = body_id
    return card


def add_pin(method: dict, out_id: str, dest_uuid: str, dest_input: str) -> None:
    pins = method.setdefault("pins", {})
    dests = pins.setdefault(out_id, {})
    dests.setdefault(dest_uuid, []).append({"input": dest_input, "transform": None})


def rebuild_helper(src: dict) -> dict:
    helper = copy.deepcopy(src)
    helper["uuid"] = nid()
    helper["pins"] = {}
    helper["joins"] = {}
    ins = helper["node"]["model"]["inputs"]["data"]
    outs = helper["node"]["model"]["outputs"]["data"]
    drop_keys = {"Record", "State", "upn", "allow_temp"}
    for store in (ins, outs):
        for key in list(store):
            if store[key].get("key") in drop_keys:
                del store[key]
    out_ids = {}
    for i, name in enumerate(INPUTS):
        in_id = nid()
        out_id = nid()
        ins[in_id] = {
            "id": in_id,
            "group": None,
            "key": name,
            "value": {
                "error": False,
                "type": "string",
                "collection": False,
                "data": "",
                "available": [
                    "string",
                    "number",
                    "boolean",
                    "Date",
                    "Array",
                    "object",
                    "file",
                    "flo",
                    "folder",
                ],
            },
            "ref": False,
            "metadata": {"index": 4 + i, "custom": True},
            "required": False,
            "flags": "d",
        }
        outs[out_id] = {
            "id": out_id,
            "group": None,
            "key": name,
            "value": {
                "error": False,
                "type": "string",
                "collection": False,
                "data": "",
                "available": [
                    "string",
                    "number",
                    "boolean",
                    "Date",
                    "Array",
                    "object",
                    "file",
                    "flo",
                    "folder",
                ],
            },
            "ref": False,
            "metadata": {"index": 4 + i, "custom": True},
            "_used": True,
        }
        out_ids[name] = out_id
    helper["_outs"] = out_ids
    return helper


def main() -> None:
    pack = json.loads(SRC.read_text(encoding="utf-8"))
    src_flo = next(iter(pack["data"]["flos"].values()))
    by = {m["uuid"]: m for m in src_flo["data"]["methods"]}
    config = pack["data"]["configs"]

    helper = rebuild_helper(by["LZvRubffwn"])
    c0 = comment_card(
        "One row only",
        (
            "Called by For Each later. Test with Marco Polo user id and an "
            "already-stamped date (same transactionId, no duplicate).\n"
            "Parent flow still does eligibility + Graph user lookup."
        ),
    )
    need_user = clone_continue_if(by["agqQoyjAgJ"], "user_id is empty")
    need_date = clone_continue_if(by["agqQoyjAgJ"], "date is empty")
    need_tid = clone_continue_if(by["agqQoyjAgJ"], "client_id is empty")
    url_chip = nid(9)
    url_compose = clone_compose(
        by["i4Upk42VTE"],
        "https://graph.microsoft.com/v1.0/users/{{{%s}}}/events" % url_chip,
        [url_chip],
    )
    subj, show, tid, d0, d1 = nid(9), nid(9), nid(9), nid(9), nid(9)
    body_text = (
        "{\n"
        '  "subject": "{{{%s}}}",\n'
        '  "isAllDay": true,\n'
        '  "showAs": "{{{%s}}}",\n'
        '  "transactionId": "{{{%s}}}",\n'
        '  "start": { "dateTime": "{{{%s}}}T00:00:00.0000000", "timeZone": "UTC" },\n'
        '  "end": { "dateTime": "{{{%s}}}T00:00:00.0000000", "timeZone": "UTC" }\n'
        "}"
    ) % (subj, show, tid, d0, d1)
    body_compose = clone_compose(
        by["4JX6V-UI6C"],
        body_text,
        [subj, show, tid, d0, d1],
    )
    post = clone_raw_post(by["zQycWzLFDr"])

    add_pin(helper, helper["_outs"]["user_id"], need_user["uuid"], need_user["_left"])
    add_pin(helper, helper["_outs"]["date"], need_date["uuid"], need_date["_left"])
    add_pin(helper, helper["_outs"]["client_id"], need_tid["uuid"], need_tid["_left"])
    add_pin(helper, helper["_outs"]["user_id"], url_compose["uuid"], url_compose["_chips"][0])
    add_pin(helper, helper["_outs"]["subject"], body_compose["uuid"], body_compose["_chips"][0])
    add_pin(helper, helper["_outs"]["showAs"], body_compose["uuid"], body_compose["_chips"][1])
    add_pin(helper, helper["_outs"]["client_id"], body_compose["uuid"], body_compose["_chips"][2])
    add_pin(helper, helper["_outs"]["date"], body_compose["uuid"], body_compose["_chips"][3])
    add_pin(helper, helper["_outs"]["end_date"], body_compose["uuid"], body_compose["_chips"][4])
    add_pin(url_compose, url_compose["_out"], post["uuid"], post["_url"])
    add_pin(body_compose, body_compose["_out"], post["uuid"], post["_body"])

    methods = [helper, c0, need_user, need_date, need_tid, url_compose, body_compose, post]
    for card in methods:
        for k in ("_left", "_chips", "_out", "_url", "_body", "_outs"):
            card.pop(k, None)

    flo_id = str(uuid.uuid4())
    orderings = {}
    chain = [m["uuid"] for m in methods]
    for a, b in zip(chain, chain[1:]):
        orderings[nid(12)] = [a, b]

    new_flo = copy.deepcopy(src_flo)
    new_flo["id"] = flo_id
    new_flo["name"] = "Stamp one holiday row"
    new_flo["description"] = (
        "POST one all-day holiday. Test: user_id=mpolo Graph id, "
        "subject=Holiday: Thanksgiving Day, showAs=busy, date=2026-11-26, "
        "end_date=2026-11-27, client_id=MRT-Holiday-2026-11-26. "
        "Assign MRT Holiday Calendar on the Raw Request card."
    )
    new_flo["data"]["uuid"] = flo_id
    new_flo["data"]["id"] = None
    new_flo["data"]["methods"] = methods
    new_flo["data"]["orderings"] = orderings
    new_flo["data"]["active_version_external_id"] = None
    new_flo["data"]["display"] = {
        "preview": [
            {"module": "control", "name": "callable", "kernel": True},
            {"module": "control", "name": "comment", "kernel": True},
            {"module": "control", "name": "continueIf", "kernel": True},
            {"module": "control", "name": "continueIf", "kernel": True},
            {"module": "control", "name": "continueIf", "kernel": True},
            {"module": "string", "name": "compose", "kernel": True},
            {"module": "string", "name": "compose", "kernel": True},
            {"module": "httpfunctions", "name": "raw", "kernel": False},
        ],
        "eventConnecterName": "Helper Flow",
        "isCallable": True,
        "isPublishable": False,
        "collapsedMethods": {"defaultState": "expanded", "overrides": []},
    }

    out = {
        "type": "flopack",
        "version": "1.6.0",
        "created": "2026-09-15T21:50:00.000Z",
        "flags": pack["flags"],
        "data": {
            "flos": {flo_id: new_flo},
            "configs": config,
            "tables": {},
            "groups": {},
        },
    }
    OUT.write_text(json.dumps(out, separators=(",", ":")), encoding="utf-8")
    print("wrote", OUT)


if __name__ == "__main__":
    main()
