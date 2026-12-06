"""Build an importable Okta Workflows 1.6.0 folder for MRT holiday calendar stamping.

Cards are cloned from real exports (local Identify Inactive 1.6.0 + official
Okta templates). Connections and table rows are omitted on purpose: Workflows
strips them on import anyway.
"""
from __future__ import annotations

import copy
import json
import secrets
import string
import uuid
from datetime import datetime, timezone
from pathlib import Path

ALPHABET = string.ascii_letters + string.digits + "-_"
TEMP = Path(r"C:\Users\Admin-JonKean\AppData\Local\Temp")
OUT_DIR = Path(r"C:\Users\Admin-JonKean\Desktop\Powershell\holidays\okta-workflows")


def nid(n: int = 10) -> str:
    return "".join(secrets.choice(ALPHABET) for _ in range(n))


def load(name: str) -> dict:
    return json.loads((TEMP / name).read_text(encoding="utf-8"))


def set_uuid(card: dict, new: str) -> dict:
    card = copy.deepcopy(card)
    card["uuid"] = new
    card["joins"] = {}
    card["pins"] = {}
    return card


def set_comment(card: dict, title: str, markdown: str) -> dict:
    card["node"]["model"]["comments"] = {"title": title, "markdown": markdown}
    return card


def set_compose_text(card: dict, text: str) -> dict:
    inputs = card["node"]["model"]["inputs"]["data"]
    text_key = next(k for k, v in inputs.items() if v.get("key") == "_text_")
    inputs[text_key]["value"]["data"] = text
    extras = [k for k in list(inputs) if inputs[k].get("key") != "_text_"]
    for k in extras:
        del inputs[k]
    return card


def set_http(card: dict, url: str, method: str, config_id: str) -> dict:
    card["node"]["model"]["config"] = config_id
    inputs = card["node"]["model"]["inputs"]["data"]
    for inp in inputs.values():
        if inp.get("key") == "URL":
            inp["value"]["data"] = url
        if inp.get("key") == "Method":
            inp["value"]["data"] = method
    return card


def helper_input(key: str, typ: str, index: int, data=None) -> dict:
    iid = nid()
    return iid, {
        "id": iid,
        "group": None,
        "key": key,
        "value": {
            "error": False,
            "type": typ,
            "collection": False,
            "data": data if data is not None else ("" if typ == "string" else None),
            "available": ["string", "number", "boolean", "Date", "Array", "object"],
        },
        "ref": False,
        "metadata": {"index": index, "custom": True, "displayname": key},
        "required": False,
        "flags": "d",
        "_used": True,
    }


def make_helper_callable(src: dict, uuid_val: str) -> dict:
    card = set_uuid(src, uuid_val)
    card["pins"] = {}
    model = card["node"]["model"]
    keep_in = {
        k: v
        for k, v in model["inputs"]["data"].items()
        if v.get("group") == "context"
    }
    keep_out = {
        k: v
        for k, v in model["outputs"]["data"].items()
        if v.get("group") == "context"
    }
    ctx_count = len(keep_in)
    for i, (key, typ, default) in enumerate(
        (("upn", "string", ""), ("allow_temp", "string", "false"))
    ):
        iid, spec = helper_input(key, typ, ctx_count + i, default)
        keep_in[iid] = spec
        oid, ospec = helper_input(key, typ, ctx_count + i, default)
        keep_out[oid] = ospec
    model["inputs"]["data"] = keep_in
    model["outputs"]["data"] = keep_out
    return card


def set_continue_if_not_empty(card: dict) -> dict:
    inputs = card["node"]["model"]["inputs"]["data"]
    for inp in inputs.values():
        if inp.get("key") == "left-operand":
            inp["value"]["type"] = "string"
            inp["value"]["data"] = ""
        if inp.get("key") == "operator":
            inp["value"]["data"] = "is not empty"
        if inp.get("key") == "right-operand":
            inp["value"]["type"] = "string"
            inp["value"]["data"] = ""
        if inp.get("key") == "message":
            inp["value"]["data"] = "UPN is required"
    return card


def set_if_not_empty(card: dict, true_uuid: str, false_uuid: str) -> dict:
    card["branches"] = {true_uuid: True, false_uuid: False}
    inputs = card["node"]["model"]["inputs"]["data"]
    for inp in inputs.values():
        if inp.get("key") == "left-operand":
            inp["value"]["type"] = "string"
            inp["value"]["data"] = ""
        if inp.get("key") == "operator":
            inp["value"]["data"] = "is not empty"
        if inp.get("key") == "right-operand":
            inp["value"]["type"] = "string"
            inp["value"]["data"] = ""
    return card


def linear_orderings(uuids: list[str]) -> dict:
    edges = {}
    for a, b in zip(uuids, uuids[1:]):
        edges[nid(12)] = [a, b]
    return edges


def preview_for(methods: list[dict]) -> list[dict]:
    preview = []
    for m in methods:
        addr = m.get("address", "")
        parts = addr.split(":")
        kernel = addr.startswith("root:kernel:")
        module = parts[2] if len(parts) > 2 else ""
        if "channels:http:" in addr and len(parts) > 4:
            module = parts[4]
        preview.append(
            {
                "module": module,
                "name": m.get("node", {}).get("key", ""),
                "kernel": kernel,
            }
        )
    return preview


def wrap_flo(
    flo_id: str,
    name: str,
    description: str,
    group_id: str,
    methods: list[dict],
    *,
    is_callable: bool,
    event_name: str | None,
    chain: list[str] | None = None,
    extra_orderings: dict | None = None,
) -> dict:
    uuids = chain if chain is not None else [m["uuid"] for m in methods]
    orderings = linear_orderings(uuids)
    if extra_orderings:
        orderings.update(extra_orderings)
    display = {
        "preview": preview_for(methods),
        "isCallable": is_callable,
        "isPublishable": False,
        "collapsedMethods": {"defaultState": "expanded", "overrides": []},
    }
    if event_name:
        display["eventConnecterName"] = event_name
    return {
        "id": flo_id,
        "name": name,
        "description": description,
        "data": {
            "id": None,
            "uuid": flo_id,
            "display": display,
            "tree": {
                "id": 2,
                "name": "empty",
                "description": "This flow has been build w/o a tree and uses the newer, async, Addressing module.",
            },
            "methods": methods,
            "model": {},
            "orderings": orderings,
            "cron": {},
            "security_level": None,
            "log": True,
            "inheritLog": True,
            "scheduled": False,
            "group": group_id,
            "templateName": None,
            "templateFlowKey": None,
            "connector_method_meta": {"inputs": {}, "outputs": {}, "options": {}},
            "monitor_flo": False,
            "actionId": None,
            "active_version_external_id": None,
            "apiSpecMethod": None,
            "apiSpecRoute": None,
            "projectApiSpecId": None,
        },
    }


OVERVIEW = """MRT holiday stamp (helper).

Test first: run this flow with
  upn = marco.polo@monterosatx.com
  allow_temp = true
Do not turn on the Office 365 event flow until Marco Polo looks correct.

Eligibility (from Graph user):
  onPremisesExtensionAttributes.extensionAttribute3 in
    Full Time | Intern | ONSITE Contractor
  TEMP only when allow_temp is true (Marco Polo test only)
  city is Boston or Basel (case-insensitive)

Busy / Free:
  home site holiday -> showAs busy, subject = that site name
  other site holiday -> showAs free, subject = other site name
  2026-05-25: Boston=Memorial Day, Basel=Whit Monday

Skip date < today. Use client_id as Graph transactionId (MRT-Holiday-yyyy-MM-dd).
If mailboxSettings is 404, wait ~2 min and retry (up to ~2 hours).
"""

USER_URL = (
    "https://graph.microsoft.com/v1.0/users/"
    "marco.polo@monterosatx.com"
    "?$select=id,userPrincipalName,city,onPremisesExtensionAttributes"
)

MAILBOX_URL = (
    "https://graph.microsoft.com/v1.0/users/"
    "marco.polo@monterosatx.com/mailboxSettings"
)

EVENT_URL = (
    "https://graph.microsoft.com/v1.0/users/"
    "marco.polo@monterosatx.com/events"
)

EVENT_JSON = """{
  "subject": "Holiday - New Year's Day",
  "isAllDay": true,
  "showAs": "busy",
  "transactionId": "MRT-Holiday-2026-01-01",
  "start": { "dateTime": "2026-01-01T00:00:00.0000000", "timeZone": "UTC" },
  "end": { "dateTime": "2026-01-02T00:00:00.0000000", "timeZone": "UTC" }
}"""

GET_USER_MD = """GET user from Graph (application auth as MRT Holiday Calendar).

URL (replace UPN with Helper Flow upn):
https://graph.microsoft.com/v1.0/users/{upn}?$select=id,userPrincipalName,city,onPremisesExtensionAttributes

After import:
1. Assign the Microsoft Graph API Connector connection on both Raw Request cards.
2. Drag Helper Flow.upn into the user/mailbox/event URLs.
3. Parse the Body. Read city and onPremisesExtensionAttributes.extensionAttribute3.
"""

GET_MAIL_MD = """GET mailboxSettings. 200 = mailbox exists. 404 = wait and retry.

URL:
https://graph.microsoft.com/v1.0/users/{upn}/mailboxSettings

Add a Wait card (2 minutes) + Continue If Status Code == 200.
Retry budget: about 2 hours for a new hire mailbox.
"""

ELIG_MD = """Continue only if eligible.

attr3 in: Full Time, Intern, ONSITE Contractor
or (attr3 == TEMP AND allow_temp == true)
AND city is Boston or Basel.

Home site = that city. Home holidays Busy; other-site holidays Free.
"""

TABLE_MD = """Tables: Search Rows on MRT Holidays 2026.

Keep rows where date >= today (Now card ISO date, first 10 chars).
For each remaining row:
  if home is Boston and boston==true -> Busy, name_boston
  if home is Boston and basel==true and name_basel not empty -> Free, name_basel
  if home is Basel  and basel==true -> Busy, name_basel
  if home is Basel  and boston==true and name_boston not empty -> Free, name_boston

POST /users/{upn}/events with Prefer: outlook.timezone="UTC"
transactionId = client_id (skip-if-exists).
"""

EVENT_MD = """POST calendar event. Connection: Microsoft Graph (client credentials).

URL: https://graph.microsoft.com/v1.0/users/{upn}/events
Method: POST
Headers: Content-Type=application/json
Body: use the Compose Event JSON card. Replace subject, showAs, dates, transactionId per row.

Leave this POST card disconnected until Marco Polo dry-run is approved.
"""

TRIGGER_MD = """After import, on this card:
1. Assign your existing Okta connection.
2. Application = Office 365 (Microsoft Office 365).
3. Application Instance = the Monte Rosa Office 365 app (not okta_flow_sso).
4. Add a Call Flow card pointing at Stamp holidays for one user.
   Map Okta User Alternate ID -> upn. allow_temp = false.
5. Keep this flow OFF until the helper works on marco.polo@monterosatx.com.
"""


def main() -> None:
    callable_src = load("callable-card.json")
    continue_src = load("continueif-card.json")
    if_src = load("if-card.json")
    comment_src = load("card-comment.json")
    compose_src = load("card-compose.json")
    parse_src = load("card-parse.json")
    http_src = load("http-raw-card.json")
    event_src = load("card-user-assigned.json")

    local = json.loads(
        Path(
            r"C:\Users\Admin-JonKean\Downloads\identifyInactiveOktaUsersV1 (1).folder"
        ).read_text(encoding="utf-8")
    )
    now_src = next(
        m
        for m in local["data"]["flos"]["467cc1ed-663e-4729-9424-e880df9f0d16"]["data"][
            "methods"
        ]
        if m.get("node", {}).get("key") == "now"
    )
    noop_src = next(
        m
        for m in local["data"]["flos"]["467cc1ed-663e-4729-9424-e880df9f0d16"]["data"][
            "methods"
        ]
        if m.get("node", {}).get("key") == "noop"
    )
    join_src = next(
        m
        for m in local["data"]["flos"]["467cc1ed-663e-4729-9424-e880df9f0d16"]["data"][
            "methods"
        ]
        if m.get("node", {}).get("key") == "join"
    )

    group_id = str(uuid.uuid4())
    table_id = str(uuid.uuid4())
    helper_id = str(uuid.uuid4())
    trigger_id = str(uuid.uuid4())
    okta_cfg = str(uuid.uuid4())
    graph_cfg = str(uuid.uuid4())

    # --- helper flow ---
    h_call = nid()
    h_c0 = nid()
    h_ifupn = nid()
    h_now = nid()
    h_c1 = nid()
    h_url_user = nid()
    h_get_user = nid()
    h_parse = nid()
    h_c2 = nid()
    h_url_mbx = nid()
    h_get_mbx = nid()
    h_c3 = nid()
    h_ifelig = nid()
    h_true = nid()
    h_false = nid()
    h_join = nid()
    h_c4 = nid()
    h_event_json = nid()
    h_c5 = nid()
    h_post = nid()

    helper_methods = [
        make_helper_callable(callable_src, h_call),
        set_comment(set_uuid(comment_src, h_c0), "How this helper works", OVERVIEW),
        set_continue_if_not_empty(set_uuid(continue_src, h_ifupn)),
        set_uuid(now_src, h_now),
        set_comment(set_uuid(comment_src, h_c1), "1. GET Entra user", GET_USER_MD),
        set_compose_text(set_uuid(compose_src, h_url_user), USER_URL),
        set_http(set_uuid(http_src, h_get_user), USER_URL, "GET", graph_cfg),
        set_uuid(parse_src, h_parse),
        set_comment(set_uuid(comment_src, h_c2), "2. Wait for mailbox", GET_MAIL_MD),
        set_compose_text(set_uuid(compose_src, h_url_mbx), MAILBOX_URL),
        set_http(set_uuid(http_src, h_get_mbx), MAILBOX_URL, "GET", graph_cfg),
        set_comment(set_uuid(comment_src, h_c3), "3. Eligibility", ELIG_MD),
        set_if_not_empty(set_uuid(if_src, h_ifelig), h_true, h_false),
        set_uuid(noop_src, h_true),
        set_uuid(noop_src, h_false),
        set_uuid(join_src, h_join),
        set_comment(set_uuid(comment_src, h_c4), "4. Table + For Each remaining dates", TABLE_MD),
        set_compose_text(set_uuid(compose_src, h_event_json), EVENT_JSON),
        set_comment(set_uuid(comment_src, h_c5), "5. POST event (keep off until approved)", EVENT_MD),
        set_http(set_uuid(http_src, h_post), EVENT_URL, "POST", graph_cfg),
    ]

    extra = {
        nid(12): [h_ifelig, h_true],
        nid(12): [h_ifelig, h_false],
        nid(12): [h_true, h_join],
        nid(12): [h_false, h_join],
    }
    helper_chain = [
        h_call,
        h_c0,
        h_ifupn,
        h_now,
        h_c1,
        h_url_user,
        h_get_user,
        h_parse,
        h_c2,
        h_url_mbx,
        h_get_mbx,
        h_c3,
        h_ifelig,
        h_join,
        h_c4,
        h_event_json,
        h_c5,
        h_post,
    ]

    helper = wrap_flo(
        helper_id,
        "Stamp holidays for one user",
        "Callable helper. Graph-stamps remaining Boston/Basel holidays on one mailbox. Test with marco.polo@monterosatx.com and allow_temp=true.",
        group_id,
        helper_methods,
        is_callable=True,
        event_name="Helper Flow",
        chain=helper_chain,
        extra_orderings=extra,
    )

    # --- trigger flow ---
    t_ev = nid()
    t_c0 = nid()
    t_compose = nid()
    t_c1 = nid()

    ev = set_uuid(event_src, t_ev)
    ev["address"] = "root:channels:http:okta:1.0.722:userAddedToApplicationMembership"
    ev["parents"]["version"] = {
        "address": "root:channels:http:okta:1.0.722",
        "key": "1.0.722",
        "data": {"name": "1.0.722", "id": 54570},
    }
    ev["parents"]["channel"] = {
        "address": "root:channels:http:okta",
        "key": "okta",
        "data": {"name": "okta", "id": 7},
    }
    ev["node"]["model"]["config"] = okta_cfg
    for inp in ev["node"]["model"]["inputs"]["data"].values():
        if inp.get("key") in ("app", "instance", "appId"):
            inp["value"]["data"] = ""

    trigger_methods = [
        ev,
        set_comment(set_uuid(comment_src, t_c0), "Wire Office 365 + Call Flow", TRIGGER_MD),
        set_compose_text(
            set_uuid(compose_src, t_compose),
            "Map Okta User Alternate ID here, then Call Flow -> Stamp holidays for one user",
        ),
        set_comment(
            set_uuid(comment_src, t_c1),
            "Keep OFF until helper dry-run is good",
            "Production must not depend on Cursor or a laptop. This event flow is the trigger. The helper does the work as the Entra app MRT Holiday Calendar.",
        ),
    ]

    trigger = wrap_flo(
        trigger_id,
        "On Office 365 assigned",
        "Event: User Assigned to Application. After import, select the Office 365 app instance and Call Flow the stamp helper. Leave OFF until tested.",
        group_id,
        trigger_methods,
        is_callable=False,
        event_name="User Assigned to Application",
    )

    pack = {
        "type": "flopack",
        "version": "1.6.0",
        "created": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.000Z"),
        "flags": {
            "auto-transform": True,
            "looseBooleans": True,
            "looseStrings": True,
            "looseNulls": True,
        },
        "data": {
            "flos": {helper_id: helper, trigger_id: trigger},
            "configs": {
                okta_cfg: {
                    "id": okta_cfg,
                    "name": "Okta",
                    "module": "okta",
                    "data": None,
                },
                graph_cfg: {
                    "id": graph_cfg,
                    "name": "Microsoft Graph",
                    "module": "httpfunctions",
                    "data": None,
                },
            },
            "tables": {
                table_id: {
                    "id": table_id,
                    "name": "MRT Holidays 2026",
                    "description": "Official 2026 Boston/Basel remaining-date list. Import rows from mrt-holidays-2026.csv after folder import.",
                    "data": {
                        "class": "simple",
                        "group_id": group_id,
                        "structure": [
                            {"name": "date", "type": "str", "default": None},
                            {"name": "boston", "type": "str", "default": None},
                            {"name": "basel", "type": "str", "default": None},
                            {"name": "name_boston", "type": "str", "default": None},
                            {"name": "name_basel", "type": "str", "default": None},
                            {"name": "client_id", "type": "str", "default": None},
                        ],
                    },
                }
            },
            "groups": {
                group_id: {
                    "id": group_id,
                    "data": {
                        "name": "MRT Holiday Calendar",
                        "description": "Stamp remaining Boston/Basel holidays onto a new hire calendar when Office 365 is assigned.",
                        "media_uri": "",
                        "path": "",
                        "code": "ORG_SHARED",
                        "blob": {},
                    },
                }
            },
        },
    }

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    folder_path = OUT_DIR / "MRT-Holiday-Calendar.folder"
    flopack_path = OUT_DIR / "MRT-Holiday-Calendar.flopack"
    text = json.dumps(pack, separators=(",", ":"))
    folder_path.write_text(text, encoding="utf-8")
    flopack_path.write_text(text, encoding="utf-8")
    pretty = OUT_DIR / "MRT-Holiday-Calendar.pretty.json"
    pretty.write_text(json.dumps(pack, indent=2), encoding="utf-8")
    print(folder_path)
    print("bytes", folder_path.stat().st_size)
    print("helper", helper_id)
    print("trigger", trigger_id)
    print("table", table_id)
    print("flows", list(pack["data"]["flos"][k]["name"] for k in pack["data"]["flos"]))


if __name__ == "__main__":
    main()
