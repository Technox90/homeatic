#!/usr/bin/env python3
"""Proxmox-Statusbericht (V187).

Liest nur, ändert nichts. Gibt keine Passwörter oder Tokens aus.

  proxmox-status-report            Bericht anzeigen und unter /home/diagnose speichern
  proxmox-status-report --check    zusätzlich Exit-Code 1, wenn es Warnungen gibt
                                   (für Smoke-Tests nach Installationen/Updates)
"""
import datetime
import json
import os
import pathlib
import re
import shutil
import socket
import subprocess
import sys
import urllib.request

DIAGNOSE = pathlib.Path(os.environ.get("PROXMOX_STATUS_DIR", "/home/diagnose"))
KEEP_REPORTS = 10
ROOT_WARN = 80
ROOT_CRIT = 90
STORAGE_WARN = 85
GUEST_DISK_WARN = 85
BACKUP_MAX_AGE_DAYS = 8

lines = []
findings = []  # (stufe, text) mit stufe in {"WARN", "INFO"}


def out(text=""):
    lines.append(text)


def section(title):
    out()
    out(f"== {title}")


def warn(text):
    findings.append(("WARN", text))


def note(text):
    findings.append(("INFO", text))


def run(args, timeout=20):
    try:
        result = subprocess.run(args, capture_output=True, text=True, timeout=timeout)
        return result.returncode, result.stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return 127, ""


def pvesh(path, *extra):
    code, text = run(["pvesh", "get", path, "--output-format", "json", *extra], timeout=30)
    if code != 0 or not text:
        return None
    try:
        return json.loads(text)
    except ValueError:
        return None


def pct(value):
    return f"{value:.0f}%"


def gib(num_bytes):
    return f"{num_bytes / 1024 ** 3:.1f} GB"


def installer_version():
    candidates = []
    state = pathlib.Path("/var/lib/proxmox-installer-monitor/installer-path")
    try:
        candidates.append(pathlib.Path(state.read_text().strip()))
    except OSError:
        pass
    candidates.append(pathlib.Path("/root/proxmox.sh"))
    for path in candidates:
        try:
            match = re.search(r"KOMPLETT-INSTALLER (V\d+)", path.read_text(errors="replace")[:4000])
        except OSError:
            continue
        if match:
            return match.group(1)
    return "unbekannt"


def report_system():
    section("System")
    code, version = run(["pveversion"])
    out(f"Proxmox:   {version or 'unbekannt'}")
    out(f"Installer: {installer_version()}")
    try:
        uptime_s = float(pathlib.Path("/proc/uptime").read_text().split()[0])
        load = os.getloadavg()
        out(f"Laufzeit:  {datetime.timedelta(seconds=int(uptime_s))} · Last {load[0]:.2f} {load[1]:.2f} {load[2]:.2f}")
    except (OSError, ValueError):
        pass
    try:
        mem = {}
        for row in pathlib.Path("/proc/meminfo").read_text().splitlines():
            key, value = row.split(":", 1)
            mem[key] = int(value.split()[0]) * 1024
        used = mem["MemTotal"] - mem["MemAvailable"]
        used_pct = used * 100 / mem["MemTotal"]
        swap_used = mem["SwapTotal"] - mem["SwapFree"]
        out(f"RAM:       {gib(used)} von {gib(mem['MemTotal'])} belegt ({pct(used_pct)}) · Swap {gib(swap_used)}")
        if used_pct >= 90:
            warn(f"RAM zu {pct(used_pct)} belegt")
    except (OSError, KeyError, ValueError, ZeroDivisionError):
        pass
    usage = shutil.disk_usage("/")
    root_pct = usage.used * 100 / usage.total
    out(f"Root-Disk: {pct(root_pct)} belegt, {gib(usage.free)} von {gib(usage.total)} frei")
    if root_pct >= ROOT_CRIT:
        warn(f"Root-Disk kritisch: {pct(root_pct)} belegt")
    elif root_pct >= ROOT_WARN:
        warn(f"Root-Disk: {pct(root_pct)} belegt")


def report_storage(node):
    section("Storage")
    data = pvesh(f"/nodes/{node}/storage")
    if data is None:
        out("nicht lesbar")
        warn("Storage-Status nicht lesbar (pvesh)")
        return
    for item in sorted(data, key=lambda x: x.get("storage", "")):
        name = item.get("storage", "?")
        total = item.get("total") or 0
        used = item.get("used") or 0
        active = item.get("active", 0) == 1
        used_pct = used * 100 / total if total else 0
        state = "aktiv" if active else "INAKTIV"
        out(f"{name:<16} {item.get('type', '?'):<8} {state:<8} {pct(used_pct):>5}  {gib(used)} / {gib(total)}")
        if item.get("enabled", 1) and not active:
            warn(f"Storage {name} ist nicht aktiv")
        elif used_pct >= STORAGE_WARN:
            warn(f"Storage {name} zu {pct(used_pct)} belegt")


def guest_onboot(node, kind, vmid):
    config = pvesh(f"/nodes/{node}/{kind}/{vmid}/config") or {}
    return str(config.get("onboot", "0")) == "1", str(config.get("agent", "0"))


def report_guests(node):
    section("Gäste")
    data = pvesh("/cluster/resources", "--type", "vm")
    if data is None:
        out("nicht lesbar")
        warn("Gästeliste nicht lesbar (pvesh)")
        return
    out(f"{'ID':<5} {'Typ':<4} {'Name':<22} {'Status':<9} {'RAM':>5} {'Disk':>5}  Hinweis")
    for guest in sorted(data, key=lambda x: x.get("vmid", 0)):
        if guest.get("node") not in (None, node) or guest.get("template"):
            continue
        vmid = guest.get("vmid")
        kind = guest.get("type", "?")
        name = guest.get("name", "?")
        status = guest.get("status", "?")
        mem_pct = guest["mem"] * 100 / guest["maxmem"] if guest.get("maxmem") else 0
        disk_pct = guest["disk"] * 100 / guest["maxdisk"] if kind == "lxc" and guest.get("maxdisk") else None
        onboot, agent = guest_onboot(node, kind, vmid)
        hint = []
        if status != "running" and onboot:
            hint.append("startet automatisch, läuft aber nicht")
            warn(f"{kind.upper()} {vmid} ({name}) läuft nicht, obwohl Autostart aktiv ist")
        if disk_pct is not None and disk_pct >= GUEST_DISK_WARN:
            hint.append("Disk fast voll")
            warn(f"LXC {vmid} ({name}): Disk zu {pct(disk_pct)} belegt")
        if kind == "qemu" and status == "running" and agent.split(",")[0] in ("1", "enabled=1"):
            code, _ = run(["qm", "agent", str(vmid), "ping"], timeout=15)
            if code == 0:
                hint.append("Guest Agent ok")
            else:
                hint.append("Guest Agent antwortet nicht")
                warn(f"VM {vmid} ({name}): QEMU Guest Agent antwortet nicht")
        disk_txt = pct(disk_pct) if disk_pct is not None else "-"
        out(f"{vmid:<5} {kind:<4} {name[:22]:<22} {status:<9} {pct(mem_pct):>5} {disk_txt:>5}  {', '.join(hint)}")


def report_host_backups(node, jobs):
    """V189: Host-Backups (proxmox-host-backup) auf dem Speicher des Backup-Jobs."""
    storage = next((j.get("storage") for j in (jobs or [])
                    if str(j.get("enabled", 1)) != "0" and j.get("storage")), None)
    if not storage:
        return
    info = pvesh(f"/storage/{storage}") or {}
    base = info.get("path")
    if not base:
        return
    files = sorted(pathlib.Path(base, "host-backup", node).glob(f"host-{node}-*.tar.zst"))
    if not files:
        out("Host-Backup: noch keines vorhanden (nächtlich 01:15 oder proxmox-backup-jetzt)")
        note("Noch kein Host-Backup (/home/Data, Konfiguration) vorhanden")
        return
    newest = files[-1]
    age = datetime.datetime.now() - datetime.datetime.fromtimestamp(newest.stat().st_mtime)
    out(f"Host-Backup: {len(files)} vorhanden, neuestes {newest.name} ({gib(newest.stat().st_size)})")
    if age.days >= BACKUP_MAX_AGE_DAYS:
        warn(f"Letztes Host-Backup ist {age.days} Tage alt")


def report_backups(node):
    section("Backups")
    jobs = pvesh("/cluster/backup")
    if jobs is None:
        out("Backup-Jobs nicht lesbar")
    else:
        enabled = [job for job in jobs if str(job.get("enabled", 1)) != "0"]
        out(f"Geplante Backup-Jobs: {len(enabled)} aktiv, {len(jobs) - len(enabled)} deaktiviert")
        for job in enabled:
            out(f"  {job.get('id', '?')}: {job.get('schedule', '?')} -> {job.get('storage', '?')} "
                f"({'alle' if job.get('all') else job.get('vmid', '?')})")
        if not enabled:
            warn("Kein aktiver Backup-Job in Proxmox geplant")
    report_host_backups(node, jobs)
    tasks = pvesh(f"/nodes/{node}/tasks", "--typefilter", "vzdump", "--limit", "5") or []
    if not tasks:
        out("Letzte Backups: keine vzdump-Läufe gefunden")
        return
    for task in tasks:
        start = datetime.datetime.fromtimestamp(task.get("starttime", 0))
        status = str(task.get("status", "läuft"))
        if len(status) > 60:
            status = status[:57] + "…"
        out(f"  {start:%d.%m.%Y %H:%M}  {status}  {task.get('id') or ''}".rstrip())
    newest = max(tasks, key=lambda t: t.get("starttime", 0))
    age = datetime.datetime.now() - datetime.datetime.fromtimestamp(newest.get("starttime", 0))
    if newest.get("status") not in (None, "OK"):
        warn(f"Letzter Backup-Lauf meldet: {newest.get('status')}")
    if age.days >= BACKUP_MAX_AGE_DAYS:
        warn(f"Letztes Backup ist {age.days} Tage alt")


def report_services():
    section("Dienste")
    code, failed = run(["systemctl", "--failed", "--plain", "--no-legend", "--no-pager"])
    failed_units = [row.split()[0] for row in failed.splitlines() if row.strip()]
    out(f"Fehlgeschlagene Dienste: {', '.join(failed_units) if failed_units else 'keine'}")
    for unit in failed_units:
        warn(f"Dienst fehlgeschlagen: {unit}")
    code, timers = run(["systemctl", "list-timers", "--all", "--plain", "--no-legend", "--no-pager"])
    wanted = re.compile(r"proxmox|pve-|dashboard|tls")
    for row in timers.splitlines():
        unit = next((part for part in row.split() if part.endswith(".timer")), "")
        if unit and wanted.search(unit):
            out(f"  Timer {unit}")
    try:
        with urllib.request.urlopen("http://127.0.0.1:9105/api/health", timeout=5) as response:
            health = json.load(response)
        ok = bool(health.get("ok"))
        out(f"Dashboard: {'ok' if ok else 'FEHLER'} {json.dumps(health)}")
        if not ok:
            warn("Dashboard meldet einen Fehler")
    except (OSError, ValueError):
        out("Dashboard: nicht erreichbar oder nicht installiert")
        if pathlib.Path("/opt/dashboard/static/index.html").exists():
            warn("Dashboard ist installiert, antwortet aber nicht")
    status = pathlib.Path("/var/lib/proxmox-installer-monitor/status.json")
    try:
        data = json.loads(status.read_text())
        out(f"Installer-Update: {data.get('status')} (lokal V{data.get('local')}, Release V{data.get('remote')})")
        if data.get("status") == "available":
            note(f"Installer-Update V{data.get('remote')} verfügbar")
    except (OSError, ValueError):
        pass


def report_updates():
    section("Paket-Updates")
    code, text = run(["apt-get", "-s", "-o", "Debug::NoLocking=1", "upgrade"], timeout=60)
    pending = [row.split()[1] for row in text.splitlines() if row.startswith("Inst ")]
    out(f"Ausstehende Updates (Stand letzte Paketliste): {len(pending)}")
    if pending:
        out("  " + ", ".join(pending[:25]) + (" …" if len(pending) > 25 else ""))
        kernel = [p for p in pending if p.startswith(("proxmox-kernel", "pve-kernel"))]
        note(f"{len(pending)} Paket-Updates ausstehend" + (" (inkl. Kernel, danach Neustart)" if kernel else ""))
    if pathlib.Path("/var/run/reboot-required").exists():
        note("Neustart ausstehend (reboot-required)")


def report_journal():
    section("Fehler im Journal (24 h)")
    code, text = run(["journalctl", "-p", "err", "--since", "24 hours ago", "--no-pager", "-q", "-o", "short"], timeout=60)
    rows = [row for row in text.splitlines() if row.strip()]
    out(f"Anzahl: {len(rows)}")
    for row in rows[-40:]:
        out("  " + row)
    if len(rows) > 50:
        warn(f"{len(rows)} Fehlermeldungen im Journal in 24 h")


def prune_reports():
    reports = sorted(DIAGNOSE.glob("proxmox-status-*.txt"))
    for old in reports[:-KEEP_REPORTS]:
        try:
            old.unlink()
        except OSError:
            pass


def main():
    check = "--check" in sys.argv[1:]
    node = socket.gethostname().split(".")[0]
    now = datetime.datetime.now()
    out(f"PROXMOX-STATUSBERICHT · {node} · {now:%d.%m.%Y %H:%M}")
    for step in (report_system, lambda: report_storage(node), lambda: report_guests(node),
                 lambda: report_backups(node), report_services, report_updates, report_journal):
        try:
            step()
        except Exception as exc:  # Bericht soll nie an einem Teil scheitern
            out(f"[Abschnitt übersprungen: {type(exc).__name__}: {exc}]")
    section("Bewertung")
    warnings = [text for level, text in findings if level == "WARN"]
    infos = [text for level, text in findings if level == "INFO"]
    if not warnings:
        out("✓ Keine Warnungen.")
    for text in warnings:
        out(f"! {text}")
    for text in infos:
        out(f"● {text}")
    report = "\n".join(lines) + "\n"
    print(report, end="")
    try:
        DIAGNOSE.mkdir(parents=True, exist_ok=True)
        target = DIAGNOSE / f"proxmox-status-{now:%Y%m%d-%H%M%S}.txt"
        target.write_text(report, encoding="utf-8")
        os.chmod(target, 0o600)
        prune_reports()
        print(f"\nGespeichert: {target}")
    except OSError as exc:
        print(f"\nNicht gespeichert: {exc}", file=sys.stderr)
    if check and warnings:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
