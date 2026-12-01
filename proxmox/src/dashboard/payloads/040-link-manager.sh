#!/usr/bin/env bash
set -Eeuo pipefail

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root ausführen."
    exit 1
}

LINKS_FILE="/var/lib/pve-sensor-dashboard-web/links.json"
WEB_DIR="$(dirname "$LINKS_FILE")"
TOOL="/usr/local/sbin/pve-dashboard-link"
EXAMPLE="/root/pve-dashboard-links-beispiel.txt"

[[ -d /opt/dashboard ]] || {
    echo "FEHLER: Das PVE Sensor Dashboard wurde nicht gefunden."
    exit 1
}

mkdir -p "$WEB_DIR"

if [[ ! -f "$LINKS_FILE" ]]; then
    echo '[]' > "$LINKS_FILE"
fi

chown pve-monitor:pve-monitor "$WEB_DIR" "$LINKS_FILE" 2>/dev/null || true
chmod 700 "$WEB_DIR"
chmod 600 "$LINKS_FILE"

cat > "$TOOL" <<'TOOL_EOF'
#!/usr/bin/env python3

import argparse
import json
import re
import secrets
import sys
from pathlib import Path
from urllib.parse import urlparse

LINKS_FILE = Path("/var/lib/pve-sensor-dashboard-web/links.json")
MAX_LINKS = 100


def normalize_url(value):
    value = value.strip()

    if not value:
        raise ValueError("Adresse/URL fehlt.")

    if "://" not in value:
        value = "http://" + value

    p = urlparse(value)

    if p.scheme not in ("http", "https") or not p.netloc:
        raise ValueError("Nur HTTP-/HTTPS-Adressen sind erlaubt.")

    return value


def read_links():
    if not LINKS_FILE.exists():
        return []

    try:
        data = json.loads(LINKS_FILE.read_text(encoding="utf-8"))
    except Exception as exc:
        raise SystemExit(f"FEHLER: links.json ist ungültig: {exc}")

    if not isinstance(data, list):
        raise SystemExit("FEHLER: links.json muss eine JSON-Liste enthalten.")

    out = []
    for item in data:
        if not isinstance(item, dict):
            continue

        link_id = str(item.get("id", "")).strip()
        name = str(item.get("name", "")).strip()
        url = str(item.get("url", "")).strip()
        target = str(item.get("target", "new")).strip()

        if link_id and name and url:
            out.append({
                "id": link_id,
                "name": name,
                "url": url,
                "target": target if target in ("new", "same") else "new",
            })

    return out


def write_links(links):
    LINKS_FILE.parent.mkdir(parents=True, exist_ok=True)

    tmp = LINKS_FILE.with_suffix(".tmp")
    tmp.write_text(
        json.dumps(links, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    tmp.chmod(0o600)
    tmp.replace(LINKS_FILE)

    # Dashboard-Webprozess läuft als pve-monitor.
    import os
    import pwd
    try:
        pw = pwd.getpwnam("pve-monitor")
        os.chown(LINKS_FILE, pw.pw_uid, pw.pw_gid)
    except Exception:
        pass


def unique_id(links):
    used = {x["id"] for x in links}

    while True:
        ident = secrets.token_hex(6)
        if ident not in used:
            return ident


def find_link(links, selector):
    # ID zuerst
    for item in links:
        if item["id"] == selector:
            return item

    # Danach exakter Name (case-insensitive)
    matches = [
        item for item in links
        if item["name"].casefold() == selector.casefold()
    ]

    if len(matches) == 1:
        return matches[0]

    if len(matches) > 1:
        raise SystemExit("FEHLER: Mehrere Einträge mit diesem Namen vorhanden. Bitte ID verwenden.")

    return None


def cmd_list(args):
    links = read_links()

    if not links:
        print("Keine Menüeinträge vorhanden.")
        return

    print(f"{'ID':<14} {'ÖFFNEN':<8} {'NAME':<28} URL")
    print("-" * 95)

    for item in links:
        print(
            f"{item['id']:<14} "
            f"{item['target']:<8} "
            f"{item['name'][:27]:<28} "
            f"{item['url']}"
        )


def cmd_add(args):
    links = read_links()

    if len(links) >= MAX_LINKS:
        raise SystemExit(f"FEHLER: Maximal {MAX_LINKS} Einträge.")

    name = args.name.strip()
    if not name:
        raise SystemExit("FEHLER: Name fehlt.")

    url = normalize_url(args.url)
    target = args.target

    # Derselbe Name + dieselbe URL nicht doppelt anlegen.
    for item in links:
        if item["name"].casefold() == name.casefold() and item["url"] == url:
            print(f"Bereits vorhanden: {item['name']} -> {item['url']}")
            return

    item = {
        "id": unique_id(links),
        "name": name,
        "url": url,
        "target": target,
    }

    links.append(item)
    write_links(links)

    print("Hinzugefügt:")
    print(f"  ID:   {item['id']}")
    print(f"  Name: {item['name']}")
    print(f"  URL:  {item['url']}")
    print(f"  Ziel: {item['target']}")


def cmd_delete(args):
    links = read_links()
    item = find_link(links, args.selector)

    if item is None:
        raise SystemExit("FEHLER: Eintrag nicht gefunden.")

    links = [x for x in links if x["id"] != item["id"]]
    write_links(links)

    print(f"Gelöscht: {item['name']} ({item['url']})")


def cmd_edit(args):
    links = read_links()
    item = find_link(links, args.selector)

    if item is None:
        raise SystemExit("FEHLER: Eintrag nicht gefunden.")

    if args.name is not None:
        new_name = args.name.strip()
        if not new_name:
            raise SystemExit("FEHLER: Neuer Name ist leer.")
        item["name"] = new_name

    if args.url is not None:
        item["url"] = normalize_url(args.url)

    if args.target is not None:
        item["target"] = args.target

    write_links(links)

    print("Geändert:")
    print(f"  ID:   {item['id']}")
    print(f"  Name: {item['name']}")
    print(f"  URL:  {item['url']}")
    print(f"  Ziel: {item['target']}")


def parse_import_line(line, lineno):
    line = line.strip()

    if not line or line.startswith("#"):
        return None

    parts = [x.strip() for x in line.split("|")]

    if len(parts) < 2 or len(parts) > 3:
        raise ValueError(
            f"Zeile {lineno}: erwartet NAME|URL oder NAME|URL|new/same"
        )

    name = parts[0]
    url = normalize_url(parts[1])
    target = parts[2].lower() if len(parts) == 3 and parts[2] else "new"

    if target not in ("new", "same"):
        raise ValueError(
            f"Zeile {lineno}: Ziel muss 'new' oder 'same' sein."
        )

    if not name:
        raise ValueError(f"Zeile {lineno}: Name fehlt.")

    return name, url, target


def cmd_import(args):
    source = Path(args.file)

    if not source.is_file():
        raise SystemExit(f"FEHLER: Datei nicht gefunden: {source}")

    links = read_links()
    added = 0
    updated = 0
    skipped = 0

    for lineno, raw in enumerate(
        source.read_text(encoding="utf-8").splitlines(),
        start=1,
    ):
        try:
            parsed = parse_import_line(raw, lineno)
        except ValueError as exc:
            raise SystemExit(f"FEHLER: {exc}")

        if parsed is None:
            continue

        name, url, target = parsed

        # Bei gleichem Namen den bestehenden Eintrag aktualisieren.
        existing = None
        for item in links:
            if item["name"].casefold() == name.casefold():
                existing = item
                break

        if existing:
            if existing["url"] == url and existing["target"] == target:
                skipped += 1
                continue

            existing["url"] = url
            existing["target"] = target
            updated += 1
        else:
            if len(links) >= MAX_LINKS:
                raise SystemExit(
                    f"FEHLER: Maximale Zahl von {MAX_LINKS} Einträgen erreicht."
                )

            links.append({
                "id": unique_id(links),
                "name": name,
                "url": url,
                "target": target,
            })
            added += 1

    write_links(links)

    print("Import abgeschlossen:")
    print(f"  Neu:          {added}")
    print(f"  Aktualisiert: {updated}")
    print(f"  Unverändert:  {skipped}")


def cmd_export(args):
    links = read_links()
    target = Path(args.file)

    lines = [
        "# PVE Dashboard Links",
        "# Format: NAME|URL|new",
        "# new  = neuer Tab",
        "# same = gleicher Tab",
        "",
    ]

    for item in links:
        lines.append(
            f"{item['name']}|{item['url']}|{item['target']}"
        )

    target.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"Exportiert: {target}")


def main():
    parser = argparse.ArgumentParser(
        prog="pve-dashboard-link",
        description="Menülinks des PVE Hardware Monitors verwalten",
    )

    sub = parser.add_subparsers(dest="command", required=True)

    p = sub.add_parser("list", help="Alle Einträge anzeigen")
    p.set_defaults(func=cmd_list)

    p = sub.add_parser("add", help="Webseite hinzufügen")
    p.add_argument("name")
    p.add_argument("url")
    p.add_argument(
        "--target",
        choices=("new", "same"),
        default="new",
        help="new = neuer Tab, same = gleicher Tab",
    )
    p.set_defaults(func=cmd_add)

    p = sub.add_parser("delete", help="Webseite löschen")
    p.add_argument("selector", help="ID oder exakter Name")
    p.set_defaults(func=cmd_delete)

    p = sub.add_parser("edit", help="Webseite ändern")
    p.add_argument("selector", help="ID oder exakter Name")
    p.add_argument("--name")
    p.add_argument("--url")
    p.add_argument("--target", choices=("new", "same"))
    p.set_defaults(func=cmd_edit)

    p = sub.add_parser("import", help="Links aus Textdatei importieren")
    p.add_argument("file")
    p.set_defaults(func=cmd_import)

    p = sub.add_parser("export", help="Links in Textdatei exportieren")
    p.add_argument("file")
    p.set_defaults(func=cmd_export)

    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
TOOL_EOF

chmod 755 "$TOOL"

cat > "$EXAMPLE" <<'EOF'
# ============================================================
# PVE Dashboard - zusätzliche Webseiten
# ============================================================
#
# Format:
# NAME|URL|new
#
# new  = Link in neuem Browser-Tab öffnen
# same = Link im gleichen Tab öffnen
#
# Eine IP ohne http:// ist ebenfalls erlaubt.
#

Fritzbox|192.168.178.1|new
NAS|https://192.168.178.183:5001|new
Home Assistant|http://192.168.178.174/|new
Paperless|http://192.168.178.104/|new
Pi-hole|http://192.168.178.135/admin/|new
NetAlertX|http://192.168.178.136/|new
EOF

chmod 600 "$EXAMPLE"

echo
echo "============================================================"
echo " PVE DASHBOARD LINK-MANAGER INSTALLIERT"
echo "============================================================"
echo
echo "Einzelnen Link hinzufügen:"
echo
echo '  pve-dashboard-link add "NAS" "https://192.168.178.183:5001"'
echo
echo "Liste anzeigen:"
echo
echo "  pve-dashboard-link list"
echo
echo "Eintrag löschen:"
echo
echo '  pve-dashboard-link delete "NAS"'
echo
echo "Mehrere Links aus Datei importieren:"
echo
echo "  pve-dashboard-link import $EXAMPLE"
echo
echo "Beispieldatei:"
echo
echo "  $EXAMPLE"
echo
echo "Die Webseite liest links.json dynamisch ein."
echo "Nach Änderungen genügt normalerweise ein Neuladen des Dashboards."
echo "============================================================"

