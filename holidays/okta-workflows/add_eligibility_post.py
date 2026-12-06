"""Add eligibility + one remaining-holiday POST to the working helper export."""
from __future__ import annotations

import copy
import json
import secrets
import string
from pathlib import Path

SRC = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\stampHolidaysForOneUser (1).flow"
)
OUT = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\stampHolidaysForOneUser-eligibility-post.flow"
)
ALPHABET = string.ascii_letters + string.digits + "-_"

CITY_OUT = "pZx9lOQtvg"
ATTR3_OUT = "C0j0K88tPZ"
ALLOW_OUT = "HIjPX0K_c"
USER_ID_OUT = "tRWzjbQ5Uj"
HELPER_UUID = "LZvRubffwn"
GET_ID_UUID = "5DDPqb0TI"
GET_CITY_UUID = "iQ5Jx5Ym4Y"
GET_ATTR3_UUID = "9SZjYJxSdp"

ELIGIBLE_LIST = ",".join(
    [
        "Full Time|",
        "Full Time|true",
        "Full Time|True",
        "Full Time|TRUE",
        "Full Time|false",
        "Full Time|False",
        "Intern|",
        "Intern|true",
        "Intern|True",
        "Intern|TRUE",
        "Intern|false",
        "Intern|False",
        "ONSITE Contractor|",
        "ONSITE Contractor|true",
        "ONSITE Contractor|True",
        "ONSITE Contractor|TRUE",
        "ONSITE Contractor|false",
        "ONSITE Contractor|False",
        "Temp|true",
        "Temp|True",
        "Temp|TRUE",
        "TEMP|true",
        "TEMP|True",
        "TEMP|TRUE",
        "temp|true",
        "temp|True",
        "temp|TRUE",
    ]
)

EVENT_JSON = (
    "{\n"
    '  "subject": "Holiday: Indigenous People\'s Day",\n'
    '  "isAllDay": true,\n'
    '  "showAs": "busy",\n'
    '  "transactionId": "MRT-Holiday-2026-10-12",\n'
    '  "start": { "dateTime": "2026-10-12T00:00:00.0000000", "timeZone": "UTC" },\n'
    '  "end": { "dateTime": "2026-10-13T00:00:00.0000000", "timeZone": "UTC" }\n'
    "}"
)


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


def clone_continue_if(src: dict, operator: str, right: str, message: str) -> dict:
    card = copy.deepcopy(src)
    card["uuid"] = nid()
    card["joins"] = {}
    card["pins"] = {}
    card["branches"] = {}
    inputs = card["node"]["model"]["inputs"]["data"]
    rebuilt = {}
    left_id = op_id = right_id = msg_id = None
    for old in inputs.values():
        new = copy.deepcopy(old)
        new["id"] = nid()
        rebuilt[new["id"]] = new
        if new["key"] == "left-operand":
            left_id = new["id"]
            new["value"]["data"] = ""
        elif new["key"] == "operator":
            op_id = new["id"]
            new["value"]["data"] = operator
        elif new["key"] == "right-operand":
            right_id = new["id"]
            new["value"]["data"] = right
            new["value"]["type"] = "string"
        elif new["key"] == "message":
            msg_id = new["id"]
            new["value"]["data"] = message
    card["node"]["model"]["inputs"]["data"] = rebuilt
    out = next(iter(card["node"]["model"]["outputs"]["data"].values()))
    out["id"] = nid()
    card["node"]["model"]["outputs"]["data"] = {out["id"]: out}
    card["_left"] = left_id
    card["_op"] = op_id
    card["_right"] = right_id
    card["_msg"] = msg_id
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
    for chip_key in chips:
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
            "metadata": {"index": len(data)},
            "flags": "d",
        }
        data[chip["id"]] = chip
        chip_ids.append(chip["id"])
    card["node"]["model"]["inputs"]["data"] = data
    out = next(iter(card["node"]["model"]["outputs"]["data"].values()))
    out = copy.deepcopy(out)
    out["id"] = nid()
    out["_used"] = True
    card["node"]["model"]["outputs"]["data"] = {out["id"]: out}
    card["_text"] = text_in["id"]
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
    url_id = method_id = body_id = None
    for old in card["node"]["model"]["inputs"]["data"].values():
        new = copy.deepcopy(old)
        new["id"] = nid()
        rebuilt[new["id"]] = new
        if new["key"] == "URL":
            url_id = new["id"]
            new["value"]["data"] = ""
        elif new["key"] == "Method":
            method_id = new["id"]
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
        if "_used" in new:
            del new["_used"]
        out_rebuilt[new["id"]] = new
    card["node"]["model"]["outputs"]["data"] = out_rebuilt
    card["_url"] = url_id
    card["_method"] = method_id
    card["_body"] = body_id
    return card


def add_pin(method: dict, out_id: str, dest_uuid: str, dest_input: str) -> None:
    pins = method.setdefault("pins", {})
    dests = pins.setdefault(out_id, {})
    dests.setdefault(dest_uuid, []).append({"input": dest_input, "transform": None})


def main() -> None:
    pack = json.loads(SRC.read_text(encoding="utf-8"))
    flo_id = next(iter(pack["data"]["flos"]))
    flo = pack["data"]["flos"][flo_id]
    methods = flo["data"]["methods"]
    by_uuid = {m["uuid"]: m for m in methods}

    helper = by_uuid[HELPER_UUID]
    helper["node"]["model"]["outputs"]["data"][ALLOW_OUT]["_used"] = True

    cont_src = by_uuid["agqQoyjAgJ"]
    compose_src = by_uuid["kqXH0_OVC"]
    raw_src = by_uuid["kIweRTQc_"]

    c_elig = comment_card(
        "Eligibility",
        (
            "Stop unless city is Boston or Basel AND attr3 is Full Time, Intern, "
            "or ONSITE Contractor. Temp is allowed only when allow_temp is true "
            "(Marco Polo test). Production trigger must pass allow_temp=false."
        ),
    )
    city_if = clone_continue_if(
        cont_src, "in", "Boston,Basel", "city is not Boston or Basel"
    )
    elig_chip_attr = nid(9)
    elig_chip_allow = nid(9)
    elig_compose = clone_compose(
        compose_src,
        "{{{%s}}}|{{{%s}}}" % (elig_chip_attr, elig_chip_allow),
        [elig_chip_attr, elig_chip_allow],
    )
    elig_if = clone_continue_if(
        cont_src,
        "in",
        ELIGIBLE_LIST,
        "not eligible (attr3 / allow_temp)",
    )
    boston_if = clone_continue_if(
        cont_src,
        "==",
        "Boston",
        "first write is Boston Indigenous People's Day only",
    )
    c_post = comment_card(
        "First write: one remaining holiday",
        (
            "Posts only Indigenous People's Day 2026-10-12 as Busy on a Boston mailbox.\n"
            "transactionId=MRT-Holiday-2026-10-12 so a rerun does not create a duplicate.\n"
            "Table For Each for the rest of the dates comes after this one event looks right.\n"
            "Do not turn on the Office 365 assigned trigger yet."
        ),
    )
    url_chip = nid(9)
    url_compose = clone_compose(
        compose_src,
        "https://graph.microsoft.com/v1.0/users/{{{%s}}}/events" % url_chip,
        [url_chip],
    )
    body_compose = clone_compose(compose_src, EVENT_JSON, [])
    post_raw = clone_raw_post(raw_src)

    add_pin(by_uuid[GET_CITY_UUID], CITY_OUT, city_if["uuid"], city_if["_left"])
    add_pin(by_uuid[GET_CITY_UUID], CITY_OUT, boston_if["uuid"], boston_if["_left"])
    add_pin(by_uuid[GET_ATTR3_UUID], ATTR3_OUT, elig_compose["uuid"], elig_compose["_chips"][0])
    add_pin(helper, ALLOW_OUT, elig_compose["uuid"], elig_compose["_chips"][1])
    add_pin(elig_compose, elig_compose["_out"], elig_if["uuid"], elig_if["_left"])
    add_pin(by_uuid[GET_ID_UUID], USER_ID_OUT, url_compose["uuid"], url_compose["_chips"][0])
    add_pin(url_compose, url_compose["_out"], post_raw["uuid"], post_raw["_url"])
    add_pin(body_compose, body_compose["_out"], post_raw["uuid"], post_raw["_body"])

    new_cards = [
        c_elig,
        city_if,
        elig_compose,
        elig_if,
        boston_if,
        c_post,
        url_compose,
        body_compose,
        post_raw,
    ]
    for card in new_cards:
        card.pop("_left", None)
        card.pop("_op", None)
        card.pop("_right", None)
        card.pop("_msg", None)
        card.pop("_text", None)
        card.pop("_chips", None)
        card.pop("_out", None)
        card.pop("_url", None)
        card.pop("_method", None)
        card.pop("_body", None)
        methods.append(card)

    chain = [GET_ATTR3_UUID] + [c["uuid"] for c in new_cards]
    orderings = flo["data"]["orderings"]
    for a, b in zip(chain, chain[1:]):
        orderings[nid(12)] = [a, b]

    preview = flo["data"]["display"]["preview"]
    preview.extend(
        [
            {"module": "control", "name": "comment", "kernel": True},
            {"module": "control", "name": "continueIf", "kernel": True},
            {"module": "string", "name": "compose", "kernel": True},
            {"module": "control", "name": "continueIf", "kernel": True},
            {"module": "control", "name": "continueIf", "kernel": True},
            {"module": "control", "name": "comment", "kernel": True},
            {"module": "string", "name": "compose", "kernel": True},
            {"module": "string", "name": "compose", "kernel": True},
            {"module": "httpfunctions", "name": "raw", "kernel": False},
        ]
    )

    flo["description"] = (
        "Eligibility + one remaining holiday POST. Test only: "
        "upn=mpolo@monterosatx.com allow_temp=true. "
        "Reassign connection MRT Holiday Calendar on every Raw Request card. "
        "Do not turn on the Office 365 assigned trigger."
    )
    flo["data"]["active_version_external_id"] = None

    pack["created"] = "2026-09-15T20:45:00.000Z"
    OUT.write_text(json.dumps(pack, separators=(",", ":")), encoding="utf-8")
    print("wrote", OUT)
    print("cards", len(methods))
    print("new", [c["uuid"] for c in new_cards])


if __name__ == "__main__":
    main()
