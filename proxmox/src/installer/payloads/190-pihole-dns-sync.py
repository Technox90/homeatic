#!/usr/bin/env python3
import fcntl
import ipaddress
import json
import os
import re
import subprocess
import sys
import time
import unicodedata
from pathlib import Path
from urllib.parse import urlparse

BASE_FILE = Path("/etc/pve-pihole-dns-sync/custom.list.base")
LINKS_FILE = Path("/var/lib/pve-sensor-dashboard-web/links.json")
STATE_FILE = Path("/var/lib/pve-pihole-dns-sync/managed-hosts.json")
LOCK_FILE = Path("/run/lock/pve-pihole-dns-sync.lock")

RFC1918 = (
    ipaddress.ip_network("10.0.0.0/8"),
    ipaddress.ip_network("172.16.0.0/12"),
    ipaddress.ip_network("192.168.0.0/16"),
)

KNOWN = {
    "pve": "pve.lan",
    "proxmox": "pve.lan",
    "homeassistant": "homeassistant.lan",
    "home assistant": "homeassistant.lan",
    "ha": "homeassistant.lan",
    "paperless": "paperless.lan",
    "paperless ngx": "paperless.lan",
    "paperless-ngx": "paperless.lan",
    "pihole": "pihole.lan",
    "pi-hole": "pihole.lan",
    "netalertx": "netalert.lan",
    "netalert": "netalert.lan",
    "uptime": "uptime.lan",
    "uptime kuma": "uptime.lan",
    "stirling": "pdf.lan",
    "stirling pdf": "pdf.lan",
    "speedtest": "speedtest.lan",
    "speedtest tracker": "speedtest.lan",
    "scrutiny": "scrutiny.lan",
    "pve-ups": "ups.lan",
    "pve ups": "ups.lan",
    "ups": "ups.lan",
}

def run(args, timeout=8):
    try:
        return subprocess.run(
            args,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=timeout,
            check=False,
        )
    except Exception as exc:
        return subprocess.CompletedProcess(args, 1, "", str(exc))

def out(args, timeout=8):
    return run(args, timeout).stdout.strip()

def private_ipv4(value):
    try:
        ip = ipaddress.ip_address(str(value or "").split("/", 1)[0].strip())
    except Exception:
        return None
    if ip.version == 4 and any(ip in net for net in RFC1918):
        return str(ip)
    return None

def first_private(text):
    for token in re.split(r"[\s,;]+", text or ""):
        ip = private_ipv4(token)
        if ip:
            return ip
    return None

def normalized_key(value):
    text = unicodedata.normalize("NFKD", str(value or ""))
    text = "".join(ch for ch in text if not unicodedata.combining(ch))
    text = text.lower().replace("_", " ").strip()
    return re.sub(r"\s+", " ", text)

def dns_name(value):
    key = normalized_key(value)
    if key in KNOWN:
        return KNOWN[key]
    slug = re.sub(r"[^a-z0-9]+", "-", key).strip("-")
    if slug.endswith("-lan"):
        slug = slug[:-4]
    return (slug[:55] + ".lan") if slug else None

def find_pihole_ct():
    for conf in sorted(Path("/etc/pve/lxc").glob("*.conf")):
        try:
            text = conf.read_text(encoding="utf-8", errors="ignore")
        except Exception:
            continue
        if re.search(r"(?m)^hostname:\s*pihole\s*$", text):
            return conf.stem
    return None

def parse_dns_hosts(raw):
    raw = re.sub(r"\x1b\[[0-9;]*m", "", raw or "").strip()
    if not raw:
        return []
    try:
        data = json.loads(raw)
    except Exception:
        return []
    if not isinstance(data, list):
        return []
    return [str(x).strip() for x in data if str(x).strip()]

LOCK_FILE.parent.mkdir(parents=True, exist_ok=True)
lock = LOCK_FILE.open("w")
try:
    fcntl.flock(lock.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
except BlockingIOError:
    sys.exit(0)

ph_id = find_pihole_ct()
if not ph_id:
    print("[HINWEIS] Pi-hole-LXC nicht gefunden; kein DNS-Sync.")
    sys.exit(0)

if "status: running" not in out(["pct", "status", ph_id], 3).lower():
    print(f"[HINWEIS] Pi-hole-LXC {ph_id} läuft nicht; kein DNS-Sync.")
    sys.exit(0)

records = {}
seq = 0

def put(host, ip, priority, source):
    global seq
    host = str(host or "").strip().lower().rstrip(".")
    ip = private_ipv4(ip)
    if not host or not ip:
        return
    if "." not in host:
        host += ".lan"
    seq += 1
    current = records.get(host)
    if (
        current is None
        or priority > current["priority"]
        or (priority == current["priority"] and seq >= current["seq"])
    ):
        records[host] = {
            "ip": ip,
            "priority": priority,
            "source": source,
            "seq": seq,
        }

# 1) GitHub-Fallback.
if BASE_FILE.is_file():
    for raw in BASE_FILE.read_text(encoding="utf-8", errors="ignore").splitlines():
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        parts = line.split()
        if len(parts) >= 2:
            put(parts[1], parts[0], 10, "github")

# 2) Dashboard: ausschließlich private IPv4-Ziele.
try:
    dashboard = json.loads(LINKS_FILE.read_text(encoding="utf-8"))
except Exception:
    dashboard = []

if isinstance(dashboard, list):
    for item in dashboard:
        if not isinstance(item, dict):
            continue
        if item.get("type", "link") != "link" or item.get("id") == "router":
            continue
        name = str(item.get("name", "")).strip()
        url = str(item.get("url", "")).strip()
        try:
            parsed = urlparse(url if "://" in url else "http://" + url)
            ip = private_ipv4(parsed.hostname)
        except Exception:
            ip = None
        host = dns_name(name)
        if host and ip:
            put(host, ip, 20, "dashboard")

# 3) Proxmox-Host.
route = out(["ip", "-4", "route", "get", "1.1.1.1"], 3)
match = re.search(r"\bsrc\s+(\d+\.\d+\.\d+\.\d+)", route)
if match:
    put("pve.lan", match.group(1), 40, "proxmox-host")

# 4) LXC.
for conf in sorted(Path("/etc/pve/lxc").glob("*.conf")):
    ctid = conf.stem
    try:
        text = conf.read_text(encoding="utf-8", errors="ignore")
    except Exception:
        continue
    hm = re.search(r"(?m)^hostname:\s*(\S+)\s*$", text)
    guest_name = hm.group(1) if hm else f"ct-{ctid}"
    host = dns_name(guest_name)
    if not host:
        continue

    ip = None
    if "status: running" in out(["pct", "status", ctid], 2).lower():
        ip = first_private(out(["pct", "exec", ctid, "--", "hostname", "-I"], 4))

    if not ip:
        nm = re.search(r"(?m)^net\d+:.*?\bip=([^,\s]+)", text)
        if nm:
            ip = private_ipv4(nm.group(1))

    if ip:
        put(host, ip, 30, f"lxc:{ctid}")

# 5) QEMU/VM über Guest Agent.
for conf in sorted(Path("/etc/pve/qemu-server").glob("*.conf")):
    vmid = conf.stem
    try:
        text = conf.read_text(encoding="utf-8", errors="ignore")
    except Exception:
        continue
    nm = re.search(r"(?m)^name:\s*(\S+)\s*$", text)
    guest_name = nm.group(1) if nm else f"vm-{vmid}"
    host = dns_name(guest_name)
    if not host:
        continue

    raw = out(["qm", "guest", "cmd", vmid, "network-get-interfaces"], 5)
    ip = None
    if raw:
        try:
            stack = [json.loads(raw)]
            while stack and not ip:
                current = stack.pop()
                if isinstance(current, dict):
                    candidate = private_ipv4(current.get("ip-address"))
                    if candidate:
                        ip = candidate
                        break
                    stack.extend(current.values())
                elif isinstance(current, list):
                    stack.extend(current)
        except Exception:
            pass

    if ip:
        put(host, ip, 30, f"qemu:{vmid}")

if not records:
    print("FEHLER: Keine verwalteten DNS-Einträge ermittelt.", file=sys.stderr)
    sys.exit(1)

# Aktuelle Pi-hole-v6 Local-DNS-Einträge direkt aus dns.hosts lesen.
current_cmd = [
    "pct", "exec", ph_id, "--",
    "docker", "exec", "pihole",
    "pihole-FTL", "--config", "dns.hosts",
]
current_result = run(current_cmd, 10)
if current_result.returncode != 0:
    print("FEHLER: Pi-hole dns.hosts konnte nicht gelesen werden.", file=sys.stderr)
    print(current_result.stderr.strip(), file=sys.stderr)
    sys.exit(1)

current_hosts = parse_dns_hosts(current_result.stdout)

try:
    old_managed = set(json.loads(STATE_FILE.read_text(encoding="utf-8")))
except Exception:
    old_managed = set()

new_managed = set(records)
replace_hosts = old_managed | new_managed

# Manuelle Pi-hole-Einträge erhalten, sofern sie nicht denselben Hostnamen
# wie ein von Proxmox verwalteter Datensatz verwenden.
preserved = []
for entry in current_hosts:
    parts = entry.split()
    if len(parts) < 2:
        continue
    names = {x.lower().rstrip(".") for x in parts[1:]}
    if names & replace_hosts:
        continue
    preserved.append(entry)

managed_entries = [
    f"{records[host]['ip']} {host}"
    for host in sorted(records)
]
final_hosts = preserved + managed_entries

if final_hosts != current_hosts:
    payload = json.dumps(final_hosts, ensure_ascii=False, separators=(",", ":"))
    set_result = run(
        [
            "pct", "exec", ph_id, "--",
            "docker", "exec", "pihole",
            "pihole-FTL", "--config", "dns.hosts", payload,
        ],
        20,
    )
    if set_result.returncode != 0:
        print("FEHLER: Pi-hole dns.hosts konnte nicht aktualisiert werden.", file=sys.stderr)
        print(set_result.stderr.strip(), file=sys.stderr)
        sys.exit(1)

STATE_FILE.parent.mkdir(parents=True, exist_ok=True)
STATE_FILE.write_text(
    json.dumps(sorted(new_managed), ensure_ascii=False, indent=2) + "\n",
    encoding="utf-8",
)
STATE_FILE.chmod(0o600)

print(
    f"[OK] Pi-hole-v6 DNS-Sync: {len(managed_entries)} automatisch verwaltete "
    f"+ {len(preserved)} manuelle Einträge."
)

# Echtes DNS prüfen.
for probe in ("pve.lan", "pihole.lan"):
    expected = records.get(probe, {}).get("ip")
    if not expected:
        continue

    actual = ""
    for _ in range(10):
        answer = out(
            ["pct", "exec", ph_id, "--", "dig", "+short", "@127.0.0.1", probe, "A", "+time=2"],
            5,
        ).splitlines()
        actual = answer[0].strip() if answer else ""
        if actual == expected:
            break
        time.sleep(1)

    if actual == expected:
        print(f"[OK] {probe} -> {actual}")
    else:
        print(
            f"[WARNUNG] {probe}: erwartet {expected}, DNS antwortet {actual or '<leer>'}.",
            file=sys.stderr,
        )
