"""Let the both-sites helper take force_city=Basel for the Marco Polo test."""
from __future__ import annotations

import copy
import json
import secrets
import string
from pathlib import Path

SRC = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\stampHolidaysForOneUser-bothsites.flow"
)
OUT = SRC
ALPHABET = string.ascii_letters + digits + "-_" if False else string.ascii_letters + string.digits + "-_"


def nid(n: int = 10) -> str:
    return "".join(secrets.choice(ALPHABET) for _ in range(n))


def main() -> None:
    pack = json.loads(SRC.read_text(encoding="utf-8"))
    flo = next(iter(pack["data"]["flos"].values()))
    methods = flo["data"]["methods"]
    helper = next(m for m in methods if m["node"]["model"]["key"] == "callable")
    city_if = next(m for m in methods if m["node"]["model"]["key"] == "if")
    noops = [m for m in methods if m["node"]["model"]["key"] == "noop"]
    join = next(m for m in methods if m["node"]["model"]["key"] == "join")
    # existing: if city==Boston, true noop -> boston posts, false noop -> basel posts
    true_noop = next(m for m in noops if city_if["branches"].get(m["uuid"]) is True)
    false_noop = next(m for m in noops if city_if["branches"].get(m["uuid"]) is False)

    in_id, out_id = nid(), nid()
    idx = 8
    helper["node"]["model"]["inputs"]["data"][in_id] = {
        "id": in_id,
        "group": None,
        "key": "force_city",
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
        "metadata": {"index": idx, "custom": True},
        "required": False,
        "flags": "d",
    }
    helper["node"]["model"]["outputs"]["data"][out_id] = {
        "id": out_id,
        "group": None,
        "key": "force_city",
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
        "metadata": {"index": idx, "custom": True},
        "_used": True,
    }

    force_if = copy.deepcopy(city_if)
    force_if["uuid"] = nid()
    force_if["pins"] = {}
    force_if["joins"] = {}
    rebuilt = {}
    left_id = None
    for old in force_if["node"]["model"]["inputs"]["data"].values():
        new = copy.deepcopy(old)
        new["id"] = nid()
        rebuilt[new["id"]] = new
        if new["key"] == "left-operand":
            left_id = new["id"]
            new["value"]["data"] = ""
        elif new["key"] == "operator":
            new["value"]["data"] = "=="
        elif new["key"] == "right-operand":
            new["value"]["data"] = "Basel"
            new["value"]["type"] = "string"
    force_if["node"]["model"]["inputs"]["data"] = rebuilt
    out = next(iter(force_if["node"]["model"]["outputs"]["data"].values()))
    out["id"] = nid()
    force_if["node"]["model"]["outputs"]["data"] = {out["id"]: out}

    noop_force_t = copy.deepcopy(true_noop)
    noop_force_t["uuid"] = nid()
    noop_force_f = copy.deepcopy(false_noop)
    noop_force_f["uuid"] = nid()
    force_if["branches"] = {noop_force_t["uuid"]: True, noop_force_f["uuid"]: False}

    helper.setdefault("pins", {}).setdefault(out_id, {})[force_if["uuid"]] = [
        {"input": left_id, "transform": None}
    ]

    methods.extend([force_if, noop_force_t, noop_force_f])

    orderings = flo["data"]["orderings"]
    # eligibility currently goes to city_if
    for key, pair in list(orderings.items()):
        if pair[1] == city_if["uuid"]:
            orderings[key] = [pair[0], force_if["uuid"]]
    orderings[nid(12)] = [force_if["uuid"], noop_force_t["uuid"]]
    orderings[nid(12)] = [force_if["uuid"], noop_force_f["uuid"]]
    orderings[nid(12)] = [noop_force_t["uuid"], false_noop["uuid"]]  # Basel posts
    orderings[nid(12)] = [noop_force_f["uuid"], city_if["uuid"]]

    flo["description"] = (
        "Remaining official dates. force_city=Basel sends Marco Polo down the Basel branch "
        "(Boston-only dates Free). allow_temp=true. Assign MRT Holiday Calendar on every "
        "Raw Request. Trigger stays off. After the test, run the Boston remaining flow "
        "to put Busy back on Oct 12 / Nov 26 / Nov 27."
    )
    pack["created"] = "2026-09-15T22:08:00.000Z"
    OUT.write_text(json.dumps(pack, separators=(",", ":")), encoding="utf-8")
    print("wrote", OUT)
    print("force_if", force_if["uuid"], "left", left_id)


if __name__ == "__main__":
    main()
