"""Basel remaining dates. New flow ID. Free events use a distinct transactionId."""
from __future__ import annotations

import csv
import json
import uuid
from datetime import date, timedelta
from pathlib import Path

SRC = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\stampHolidaysForOneUser-remaining-mailboxid.flow"
)
CSV_PATH = Path(r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\mrt-holidays-2026.csv")
OUT = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\stampHolidaysForOneUser-basel.flow"
)
TODAY = date(2026, 9, 15)
BOSTON_IF = "w-iDb90yJi"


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
    tid = rec["client_id"]
    start = date.fromisoformat(rec["date"])
    end = start + timedelta(days=1)
    payload = {
        "subject": f"Holiday: {name}",
        "isAllDay": True,
        "showAs": show,
        "transactionId": tid,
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


def main() -> None:
    rows = remaining()
    pack = json.loads(SRC.read_text(encoding="utf-8"))
    old_id = next(iter(pack["data"]["flos"]))
    flo = pack["data"]["flos"].pop(old_id)
    new_id = str(uuid.uuid4())
    flo["id"] = new_id
    flo["data"]["uuid"] = new_id
    flo["data"]["id"] = None
    flo["data"]["active_version_external_id"] = None
    pack["data"]["flos"][new_id] = flo

    bodies = []
    for m in flo["data"]["methods"]:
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
        if not text_in:
            continue
        data = text_in["value"].get("data") or ""
        if '"transactionId"' in data and '"isAllDay"' in data:
            bodies.append(text_in)

    if len(bodies) != len(rows):
        raise SystemExit(f"compose bodies {len(bodies)} != remaining rows {len(rows)}")
    for inp, rec in zip(bodies, rows):
        inp["value"]["data"] = basel_json(rec)

    flo["name"] = "Stamp remaining Basel holidays v2"
    flo["description"] = (
        "Basel remaining dates. Shared dates Out of Office. Boston-only dates Free. "
        "Official transactionId = client_id. city == Basel. "
        "allow_temp=false in production."
    )
    pack["created"] = "2026-09-15T22:14:00.000Z"
    OUT.write_text(json.dumps(pack, separators=(",", ":")), encoding="utf-8")
    print("new", new_id)
    print("wrote", OUT)
    print(bodies[0]["value"]["data"][:220])


if __name__ == "__main__":
    main()
