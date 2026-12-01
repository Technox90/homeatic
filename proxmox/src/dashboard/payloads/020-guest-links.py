from pathlib import Path
import json
import re
import sys

links_path = Path(sys.argv[1])
discovered_path = Path(sys.argv[2])

try:
    links = json.loads(
        links_path.read_text(encoding="utf-8")
    )
except Exception:
    links = []

if not isinstance(links, list):
    links = []

existing_names = {
    str(item.get("name", "")).strip().casefold()
    for item in links
    if isinstance(item, dict)
    and str(item.get("name", "")).strip()
}

existing_ids = {
    str(item.get("id", "")).strip()
    for item in links
    if isinstance(item, dict)
    and str(item.get("id", "")).strip()
}

added = []

for raw in discovered_path.read_text(
    encoding="utf-8"
).splitlines():
    parts = raw.split("\t", 3)

    if len(parts) != 4:
        continue

    ctid, hostname, name, url = [
        value.strip()
        for value in parts
    ]

    if not name or not url:
        continue

    if name.casefold() in existing_names:
        continue

    base = re.sub(
        r"[^a-z0-9]+",
        "-",
        hostname.casefold(),
    ).strip("-") or f"ct-{ctid}"

    link_id = f"auto-{base}"

    if link_id in existing_ids:
        link_id = f"{link_id}-{ctid or 'ct'}"

    links.append({
        "id": link_id,
        "type": "link",
        "name": name,
        "url": url,
        "target": "new",
        "group": "",
    })

    existing_names.add(name.casefold())
    existing_ids.add(link_id)
    added.append((ctid, name, url))

if added:
    temp = links_path.with_suffix(".json.v134.tmp")
    temp.write_text(
        json.dumps(
            links,
            ensure_ascii=False,
            indent=2,
        ) + "\n",
        encoding="utf-8",
    )
    temp.chmod(0o600)
    temp.replace(links_path)

print(
    f"[OK] Dashboard CT-Abgleich V134: "
    f"{len(added)} fehlende Link(s) ergänzt."
)

for ctid, name, url in added:
    print(f"  CT {ctid}: {name} -> {url}")
