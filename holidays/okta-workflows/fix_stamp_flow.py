"""Patch the exported helper so the city/$select GET uses user id, not UPN."""
from __future__ import annotations

import copy
import json
import secrets
import string
import uuid
from pathlib import Path

SRC = Path(r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\stampHolidaysForOneUser.flow")
OUT = Path(r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\stampHolidaysForOneUser-fixed.flow")
ALPHABET = string.ascii_letters + string.digits + "-_"


def nid(n: int = 10) -> str:
    return "".join(secrets.choice(ALPHABET) for _ in range(n))


def main() -> None:
    pack = json.loads(SRC.read_text(encoding="utf-8"))
    flo_id_old = next(iter(pack["data"]["flos"]))
    flo = pack["data"]["flos"][flo_id_old]
    methods = flo["data"]["methods"]
    by_uuid = {m["uuid"]: m for m in methods}

    # Third Raw Request (GET user by id): put $select in Query object, not the URL.
    profile_raw = by_uuid["kIweRTQc_"]
    for inp in profile_raw["node"]["model"]["inputs"]["data"].values():
        if inp.get("key") == "Query":
            inp["value"]["type"] = "object"
            inp["value"]["data"] = {
                "$select": "id,userPrincipalName,city,onPremisesExtensionAttributes"
            }
            inp["value"]["error"] = False

    # Clone Parse + Get from cards that already imported in this org.
    parse_src = by_uuid["4PDJeZOYA"]
    get_src = by_uuid["5DDPqb0TI"]
    profile_body_id = "kWfpMzBS0j"

    parse2 = copy.deepcopy(parse_src)
    parse2_uuid = nid()
    parse2["uuid"] = parse2_uuid
    parse2["joins"] = {}
    parse2["pins"] = {}
    parse_in = next(iter(parse2["node"]["model"]["inputs"]["data"].values()))
    parse_in["id"] = nid()
    parse_out = next(iter(parse2["node"]["model"]["outputs"]["data"].values()))
    parse_out["id"] = nid()
    parse2["node"]["model"]["inputs"]["data"] = {parse_in["id"]: parse_in}
    parse2["node"]["model"]["outputs"]["data"] = {parse_out["id"]: parse_out}
    profile_raw["pins"] = {
        profile_body_id: {parse2_uuid: [{"input": parse_in["id"], "transform": None}]}
    }

    def make_get(path: str, from_parse: bool = True) -> dict:
        card = copy.deepcopy(get_src)
        card["uuid"] = nid()
        card["joins"] = {}
        card["pins"] = {}
        inputs = card["node"]["model"]["inputs"]["data"]
        obj = next(v for v in inputs.values() if v["key"] == "object")
        pth = next(v for v in inputs.values() if v["key"] == "path")
        obj["id"] = nid()
        pth["id"] = nid()
        pth["value"]["data"] = path
        card["node"]["model"]["inputs"]["data"] = {obj["id"]: obj, pth["id"]: pth}
        out = next(iter(card["node"]["model"]["outputs"]["data"].values()))
        out["id"] = nid()
        card["node"]["model"]["outputs"]["data"] = {out["id"]: out}
        if from_parse:
            parse2["pins"].setdefault(parse_out["id"], {})[card["uuid"]] = [
                {"input": obj["id"], "transform": None}
            ]
        return card

    get_city = make_get("city")
    get_attr3 = make_get("onPremisesExtensionAttributes.extensionAttribute3")

    methods.extend([parse2, get_city, get_attr3])
    orderings = flo["data"]["orderings"]
    orderings[nid(12)] = ["kIweRTQc_", parse2_uuid]
    orderings[nid(12)] = [parse2_uuid, get_city["uuid"]]
    orderings[nid(12)] = [get_city["uuid"], get_attr3["uuid"]]

    flo["description"] = (
        "GET user by UPN, GET mailbox, GET city/attr3 by id. "
        "Test: upn=mpolo@monterosatx.com allow_temp=true. "
        "Reassign connection MRT Holiday Calendar on all Raw Request cards."
    )
    flo["data"]["display"]["preview"].extend(
        [
            {"module": "json", "name": "parse", "kernel": True},
            {"module": "object", "name": "get", "kernel": True},
            {"module": "object", "name": "get", "kernel": True},
        ]
    )
    flo["data"]["active_version_external_id"] = None

    new_id = str(uuid.uuid4())
    flo["id"] = new_id
    flo["data"]["uuid"] = new_id
    pack["data"]["flos"] = {new_id: flo}
    pack["created"] = "2026-09-15T20:30:00.000Z"

    OUT.write_text(json.dumps(pack, separators=(",", ":")), encoding="utf-8")
    print(OUT)
    print("bytes", OUT.stat().st_size)
    print("parse2", parse2_uuid)
    print("get_city", get_city["uuid"], "get_attr3", get_attr3["uuid"])


if __name__ == "__main__":
    main()
