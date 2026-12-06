"""Clone the working POST for every remaining official Boston holiday."""
from __future__ import annotations

import copy
import csv
import json
import secrets
import string
from datetime import date, timedelta
from pathlib import Path

SRC = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\stampHolidaysForOneUser (2).flow"
)
CSV_PATH = Path(r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\mrt-holidays-2026.csv")
OUT = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\stampHolidaysForOneUser-remaining.flow"
)
ALPHABET = string.ascii_letters + string.digits + "-_"
TODAY = date(2026, 9, 15)
URL_COMPOSE = "i4Upk42VTE"
URL_OUT = "YmdVa7ua17"
EXISTING_POST = "zQycWzLFDr"
EXISTING_BODY = "4JX6V-UI6C"
EXISTING_IPD = "MRT-Holiday-2026-10-12"


def nid(n: int = 10) -> str:
    return "".join(secrets.choice(ALPHABET) for _ in range(n))


def remaining_boston() -> list[dict]:
    rows = []
    with CSV_PATH.open(encoding="utf-8-sig", newline="") as fh:
        for rec in csv.DictReader(fh):
            d = date.fromisoformat(rec["date"])
            if d <= TODAY:
                continue
            if rec["boston"].strip().lower() != "true":
                continue
            rows.append(rec)
    return rows


def event_json(rec: dict) -> str:
    start = date.fromisoformat(rec["date"])
    end = start + timedelta(days=1)
    name = rec["name_boston"]
    payload = {
        "subject": f"Holiday: {name}",
        "isAllDay": True,
        "showAs": "oof",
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
        new = copy.deepcopy(old)
        new["id"] = nid()
        if new["key"] == "_text_":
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


def main() -> None:
    rows = remaining_boston()
    extra = [r for r in rows if r["client_id"] != EXISTING_IPD]
    pack = json.loads(SRC.read_text(encoding="utf-8"))
    flo_id = next(iter(pack["data"]["flos"]))
    flo = pack["data"]["flos"][flo_id]
    methods = flo["data"]["methods"]
    by_uuid = {m["uuid"]: m for m in methods}

    body_src = by_uuid[EXISTING_BODY]
    raw_src = by_uuid[EXISTING_POST]
    url_card = by_uuid[URL_COMPOSE]

    comment = next(m for m in methods if m["uuid"] == "1CTgRHR0yi")
    comment["node"]["model"]["comments"] = {
        "title": "Remaining official Boston holidays",
        "markdown": (
            "Posts every official remaining Boston holiday after 2026-09-15 as Out of Office.\n"
            "Same dates as MRT Holidays 2026. transactionId = client_id.\n"
            "Indigenous People's Day already exists; that POST returns the same event.\n"
            "Test only: mpolo@monterosatx.com allow_temp=true. Trigger stays off."
        ),
    }

    new_cards = []
    prev = EXISTING_POST
    for rec in extra:
        body = clone_compose(body_src, event_json(rec))
        post = clone_raw(raw_src)
        add_pin(url_card, URL_OUT, post["uuid"], post["_url"])
        add_pin(body, body["_out"], post["uuid"], post["_body"])
        new_cards.extend([body, post])
        body.pop("_out", None)
        post.pop("_url", None)
        post.pop("_body", None)

    for card in new_cards:
        methods.append(card)

    orderings = flo["data"]["orderings"]
    chain = [prev] + [c["uuid"] for c in new_cards]
    for a, b in zip(chain, chain[1:]):
        orderings[nid(12)] = [a, b]

    preview = flo["data"]["display"]["preview"]
    for _ in extra:
        preview.extend(
            [
                {"module": "string", "name": "compose", "kernel": True},
                {"module": "httpfunctions", "name": "raw", "kernel": False},
            ]
        )

    flo["name"] = "Stamp remaining Boston holidays"
    flo["description"] = (
        "Eligibility plus one POST per official remaining Boston holiday after 2026-09-15. "
        "Test only: upn=mpolo@monterosatx.com allow_temp=true. "
        "Reassign MRT Holiday Calendar on every Raw Request card. "
        "Do not turn on the Office 365 assigned trigger."
    )
    flo["data"]["active_version_external_id"] = None
    pack["created"] = "2026-09-15T21:40:00.000Z"
    OUT.write_text(json.dumps(pack, separators=(",", ":")), encoding="utf-8")
    print("wrote", OUT)
    print("existing IPD plus extra posts", len(extra))
    for rec in rows:
        print(rec["date"], rec["client_id"], rec["name_boston"])


if __name__ == "__main__":
    main()
