"""Use user id for mailboxSettings GET so the URL never contains @."""
from __future__ import annotations

import json
from pathlib import Path

SRC = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\stampHolidaysForOneUser-remaining.flow"
)
OUT = Path(
    r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows\stampHolidaysForOneUser-remaining-mailboxid.flow"
)

HELPER = "LZvRubffwn"
GET_USER = "p520pA-Gc"
MAIL_COMPOSE = "uZQQxmv3i"
MAIL_RAW = "NbFjlM_-s"
PARSE_USER = "4PDJeZOYA"
GET_ID = "5DDPqb0TI"
CITY_COMPOSE = "3yGR-yTiR"
UPN_OUT = "s9KL7YKlX"
ID_OUT = "tRWzjbQ5Uj"
MAIL_CHIP = "QlGnR4X_WW"


def main() -> None:
    pack = json.loads(SRC.read_text(encoding="utf-8"))
    flo = next(iter(pack["data"]["flos"].values()))
    methods = flo["data"]["methods"]
    by_uuid = {m["uuid"]: m for m in methods}

    helper_pins = by_uuid[HELPER]["pins"]
    if UPN_OUT in helper_pins and MAIL_COMPOSE in helper_pins[UPN_OUT]:
        del helper_pins[UPN_OUT][MAIL_COMPOSE]
        if not helper_pins[UPN_OUT]:
            del helper_pins[UPN_OUT]

    get_id = by_uuid[GET_ID]
    pins = get_id.setdefault("pins", {})
    dests = pins.setdefault(ID_OUT, {})
    dests[MAIL_COMPOSE] = [{"input": MAIL_CHIP, "transform": None}]

    orderings = flo["data"]["orderings"]
    drop_pairs = {
        (GET_USER, MAIL_COMPOSE),
        (MAIL_COMPOSE, MAIL_RAW),
        (MAIL_RAW, PARSE_USER),
        (GET_ID, CITY_COMPOSE),
    }
    for key, pair in list(orderings.items()):
        if tuple(pair) in drop_pairs:
            del orderings[key]

    orderings["mbxFixA1b2c3"] = [GET_USER, PARSE_USER]
    orderings["mbxFixD4e5f6"] = [GET_ID, MAIL_COMPOSE]
    orderings["mbxFixG7h8i9"] = [MAIL_COMPOSE, MAIL_RAW]
    orderings["mbxFixJ0k1l2"] = [MAIL_RAW, CITY_COMPOSE]

    flo["description"] = (
        "Remaining Boston holiday POSTs. Mailbox GET uses user id, not UPN. "
        "Test only: upn=mpolo@monterosatx.com allow_temp=true. "
        "Reassign MRT Holiday Calendar on every Raw Request card. "
        "Do not turn on the Office 365 assigned trigger."
    )
    flo["data"]["active_version_external_id"] = None
    pack["created"] = "2026-09-15T21:45:00.000Z"
    OUT.write_text(json.dumps(pack, separators=(",", ":")), encoding="utf-8")
    print("wrote", OUT)
    print("helper upn pins", json.dumps(by_uuid[HELPER]["pins"]))
    print("get id pins", json.dumps(get_id["pins"]))
    print("orderings involving mailbox:")
    for pair in orderings.values():
        if MAIL_COMPOSE in pair or MAIL_RAW in pair or GET_ID in pair or PARSE_USER in pair:
            print(" ", pair)


if __name__ == "__main__":
    main()
