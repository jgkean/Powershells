"""One importable helper: remaining official dates, Boston Busy / Basel Free+Busy."""
from __future__ import annotations

import copy
import csv
import json
import secrets
import string
from datetime import date, timedelta
from pathlib import Path

SRC = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\stampHolidaysForOneUser-remaining-mailboxid.flow"
)
CSV_PATH = Path(r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\mrt-holidays-2026.csv")
IF_SRC = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\MRT-Holiday-Calendar.pretty.json"
)
OUT = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\stampHolidaysForOneUser-bothsites.flow"
)
ALPHABET = string.ascii_letters + string.digits + "-_"
TODAY = date(2026, 9, 15)
BOSTON_IF = "w-iDb90yJi"
ELIG_IF = "Dhhm3dsox8"
URL_COMPOSE = "i4Upk42VTE"
URL_OUT = "YmdVa7ua17"
GET_ID = "5DDPqb0TI"
ID_OUT = "tRWzjbQ5Uj"
BODY_SRC = "4JX6V-UI6C"
POST_SRC = "zQycWzLFDr"
CITY_OUT = "pZx9lOQtvg"
GET_CITY = "iQ5Jx5Ym4Y"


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


def event_json(rec: dict, city: str) -> str | None:
    boston = rec["boston"].lower() == "true"
    basel = rec["basel"].lower() == "true"
    if city == "Boston":
        if boston:
            name, show = rec["name_boston"], "oof"
        elif basel:
            name, show = rec["name_basel"], "free"
        else:
            return None
    else:
        if basel:
            name, show = rec["name_basel"], "oof"
        elif boston:
            name, show = rec["name_boston"], "free"
        else:
            return None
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


def clone_compose(src: dict, text: str) -> dict:
    card = copy.deepcopy(src)
    card["uuid"] = nid()
    card["joins"] = {}
    card["pins"] = {}
    card["branches"] = {}
    inputs = {}
    for old in card["node"]["model"]["inputs"]["data"].values():
        if old["key"] != "_text_":
            continue
        new = copy.deepcopy(old)
        new["id"] = nid()
        new["value"]["data"] = text
        inputs[new["id"]] = new
    card["node"]["model"]["inputs"]["data"] = inputs
    out = copy.deepcopy(next(iter(card["node"]["model"]["outputs"]["data"].values())))
    out["id"] = nid()
    out["_used"] = True
    card["node"]["model"]["outputs"]["data"] = {out["id"]: out}
    card["_out"] = out["id"]
    return card


def clone_raw(src: dict) -> dict:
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
    outs = {}
    for old in card["node"]["model"]["outputs"]["data"].values():
        new = copy.deepcopy(old)
        new["id"] = nid()
        new.pop("_used", None)
        outs[new["id"]] = new
    card["node"]["model"]["outputs"]["data"] = outs
    card["_url"] = url_id
    card["_body"] = body_id
    return card


def add_pin(method: dict, out_id: str, dest_uuid: str, dest_input: str) -> None:
    pins = method.setdefault("pins", {})
    dests = pins.setdefault(out_id, {})
    dests.setdefault(dest_uuid, []).append({"input": dest_input, "transform": None})


def take_kernel(pretty: dict, key: str) -> dict:
    for flo in pretty["data"]["flos"].values():
        for m in flo["data"]["methods"]:
            if m["node"]["model"].get("key") == key:
                card = copy.deepcopy(m)
                card["uuid"] = nid()
                card["joins"] = {}
                card["pins"] = {}
                return card
    raise KeyError(key)


def main() -> None:
    rows = remaining()
    pack = json.loads(SRC.read_text(encoding="utf-8"))
    pretty = json.loads(IF_SRC.read_text(encoding="utf-8"))
    flo = next(iter(pack["data"]["flos"].values()))
    methods = flo["data"]["methods"]
    by = {m["uuid"]: m for m in methods}

    # Drop the Boston-only gate. Existing 14 POSTs stay as the Boston path.
    methods[:] = [m for m in methods if m["uuid"] != BOSTON_IF]
    by = {m["uuid"]: m for m in methods}
    orderings = flo["data"]["orderings"]
    for key, pair in list(orderings.items()):
        if BOSTON_IF in pair:
            del orderings[key]

    if_card = take_kernel(pretty, "if")
    noop_t = take_kernel(pretty, "noop")
    noop_f = take_kernel(pretty, "noop")
    join = take_kernel(pretty, "join")
    if_card["branches"] = {noop_t["uuid"]: True, noop_f["uuid"]: False}
    for inp in if_card["node"]["model"]["inputs"]["data"].values():
        if inp["key"] == "operator":
            inp["value"]["data"] = "=="
        elif inp["key"] == "right-operand":
            inp["value"]["data"] = "Boston"
            inp["value"]["type"] = "string"
    if_left = next(
        v["id"]
        for v in if_card["node"]["model"]["inputs"]["data"].values()
        if v["key"] == "left-operand"
    )
    add_pin(by[GET_CITY], CITY_OUT, if_card["uuid"], if_left)

    body_src = by[BODY_SRC]
    raw_src = by[POST_SRC]
    url_card = by[URL_COMPOSE]

    basel_cards = []
    for rec in rows:
        text = event_json(rec, "Basel")
        if not text:
            continue
        body = clone_compose(body_src, text)
        post = clone_raw(raw_src)
        add_pin(url_card, URL_OUT, post["uuid"], post["_url"])
        add_pin(body, body["_out"], post["uuid"], post["_body"])
        body.pop("_out", None)
        post.pop("_url", None)
        post.pop("_body", None)
        basel_cards.extend([body, post])

    # First remaining Boston compose after the comment is already in the file.
    first_boston = "1CTgRHR0yi"  # comment before IPD compose
    last_boston = None
    succ = {}
    for pair in orderings.values():
        succ.setdefault(pair[0], []).append(pair[1])
    cur = first_boston
    seen = set()
    while cur and cur not in seen:
        seen.add(cur)
        last_boston = cur
        nxt = succ.get(cur, [])
        cur = nxt[0] if len(nxt) == 1 else None

    methods.extend([if_card, noop_t, noop_f, join, *basel_cards])

    # eligibility -> if; if -> both noops; true -> existing comment/posts; false -> basel posts; both -> join
    orderings[nid(12)] = [ELIG_IF, if_card["uuid"]]
    orderings[nid(12)] = [if_card["uuid"], noop_t["uuid"]]
    orderings[nid(12)] = [if_card["uuid"], noop_f["uuid"]]
    orderings[nid(12)] = [noop_t["uuid"], first_boston]
    if last_boston:
        orderings[nid(12)] = [last_boston, join["uuid"]]
    if basel_cards:
        orderings[nid(12)] = [noop_f["uuid"], basel_cards[0]["uuid"]]
        for a, b in zip(basel_cards, basel_cards[1:]):
            orderings[nid(12)] = [a["uuid"], b["uuid"]]
        orderings[nid(12)] = [basel_cards[-1]["uuid"], join["uuid"]]
    else:
        orderings[nid(12)] = [noop_f["uuid"], join["uuid"]]

    # Remove old elig -> Boston-if leftover already deleted; remove elig -> comment if it skipped the Boston if
    for key, pair in list(orderings.items()):
        if pair == [ELIG_IF, first_boston] or pair == [ELIG_IF, BOSTON_IF]:
            del orderings[key]
        if pair[0] == BOSTON_IF or pair[1] == BOSTON_IF:
            del orderings[key]

    flo["name"] = "Stamp remaining holidays both sites"
    flo["description"] = (
        "Eligibility then remaining official dates. Boston=Busy on Boston dates. "
        "Basel=Busy on Basel dates and Free on Boston-only dates. "
        "Test: upn=mpolo@monterosatx.com allow_temp=true. "
        "Assign MRT Holiday Calendar on every Raw Request. Trigger stays off."
    )
    flo["data"]["active_version_external_id"] = None
    pack["created"] = "2026-09-15T22:05:00.000Z"
    OUT.write_text(json.dumps(pack, separators=(",", ":")), encoding="utf-8")
    print("wrote", OUT)
    print("basel cards", len(basel_cards), "rows", len(rows))
    print("last boston", last_boston)


if __name__ == "__main__":
    main()
