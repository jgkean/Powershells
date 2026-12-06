import json
from pathlib import Path

p = Path(__file__).with_name("stampHolidaysForOneUser-tableparent.flow")
pack = json.loads(p.read_text(encoding="utf-8"))
flo = next(iter(pack["data"]["flos"].values()))
print("FLO", flo["name"], flo["id"])
for m in flo["data"]["methods"]:
    node = m["node"]
    name = node["data"]["name"]
    addr = m.get("address")
    model = node.get("model") or {}
    ins = (model.get("inputs") or {}).get("data") or {}
    simple = []
    for i in ins.values():
        data = (i.get("value") or {}).get("data")
        if isinstance(data, str) and len(data) > 100:
            data = data[:100] + "..."
        simple.append(f"{i.get('key')}={data}")
    print(m["uuid"], name, addr)
    if simple:
        print("  ins", simple[:10])
