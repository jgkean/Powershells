import json
import re
from pathlib import Path

raw = Path(
    r"C:\Users\Admin-JonKean\Desktop\IntuneDeploy\identifyInactiveOktaUsersV1-expanded.folder"
).read_text(encoding="utf-8", errors="replace")
print("searchRows count", raw.count("searchRows"))
for m in re.finditer(r'"key": "searchRows"', raw):
    start = max(0, m.start() - 1500)
    end = min(len(raw), m.start() + 5000)
    snippet = raw[start:end]
    print("=" * 60)
    print(snippet)
    break
