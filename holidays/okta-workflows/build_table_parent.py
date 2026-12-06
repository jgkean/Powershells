"""Eligibility-only parent. User adds Search Rows + For Each in the console."""
from __future__ import annotations

import json
from pathlib import Path

SRC = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\stampHolidaysForOneUser-remaining-mailboxid.flow"
)
OUT = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\stampHolidaysForOneUser-tableparent.flow"
)

KEEP_THROUGH = "Dhhm3dsox8"  # last eligibility Continue If


def main() -> None:
    pack = json.loads(SRC.read_text(encoding="utf-8"))
    flo = next(iter(pack["data"]["flos"].values()))
    pairs = list(flo["data"]["orderings"].values())
    succ = {}
    for a, b in pairs:
        succ.setdefault(a, []).append(b)

    keep = set()
    cur = "LZvRubffwn"
    while cur:
        keep.add(cur)
        if cur == KEEP_THROUGH:
            break
        nxt = succ.get(cur, [])
        cur = nxt[0] if nxt else None

    methods = [m for m in flo["data"]["methods"] if m["uuid"] in keep]
    by = {m["uuid"]: m for m in methods}
    flo["data"]["methods"] = methods

    orderings = {}
    for key, pair in flo["data"]["orderings"].items():
        if pair[0] in keep and pair[1] in keep:
            orderings[key] = pair
    flo["data"]["orderings"] = orderings

    # drop pins that point at removed cards
    for m in methods:
        pins = m.get("pins") or {}
        for out_id, dests in list(pins.items()):
            for dest in list(dests):
                if dest not in keep:
                    del dests[dest]
            if not dests:
                del pins[out_id]

    comment = next(
        m
        for m in methods
        if m["node"]["data"]["name"] == "Comment"
        and "Eligibility" in (m["node"]["model"].get("comments") or {}).get("title", "")
    )
    comment["node"]["model"]["comments"] = {
        "title": "Next: Search Rows + For Each",
        "markdown": (
            "After this eligibility check, add Tables Search Rows on MRT Holidays 2026, "
            "then List For Each calling Stamp one holiday row.\n"
            "Do not turn on the Office 365 assigned trigger."
        ),
    }

    flo["name"] = "Stamp holidays for one user (table parent)"
    flo["description"] = (
        "Eligibility + Graph user/city/attr3 only. Add Search Rows + For Each in the console. "
        "Test: upn=mpolo@monterosatx.com allow_temp=true. "
        "Assign MRT Holiday Calendar on the three GET Raw Request cards. Trigger stays off."
    )
    flo["data"]["active_version_external_id"] = None
    flo["data"]["display"]["preview"] = [
        {"module": "control", "name": "callable", "kernel": True},
        {"module": "date", "name": "now", "kernel": True},
        {"module": "control", "name": "continueIf", "kernel": True},
        {"module": "string", "name": "compose", "kernel": True},
        {"module": "httpfunctions", "name": "raw", "kernel": False},
        {"module": "json", "name": "parse", "kernel": True},
        {"module": "object", "name": "get", "kernel": True},
        {"module": "string", "name": "compose", "kernel": True},
        {"module": "httpfunctions", "name": "raw", "kernel": False},
        {"module": "string", "name": "compose", "kernel": True},
        {"module": "httpfunctions", "name": "raw", "kernel": False},
        {"module": "json", "name": "parse", "kernel": True},
        {"module": "object", "name": "get", "kernel": True},
        {"module": "object", "name": "get", "kernel": True},
        {"module": "control", "name": "comment", "kernel": True},
        {"module": "control", "name": "continueIf", "kernel": True},
        {"module": "string", "name": "compose", "kernel": True},
        {"module": "control", "name": "continueIf", "kernel": True},
    ]
    pack["created"] = "2026-09-15T21:58:00.000Z"
    OUT.write_text(json.dumps(pack, separators=(",", ":")), encoding="utf-8")
    print("wrote", OUT)
    print("kept", [m["uuid"] + " " + m["node"]["data"]["name"] for m in methods])


if __name__ == "__main__":
    main()
