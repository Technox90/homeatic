#!/usr/bin/env python3
"""Zeigt, welche festgepinnten Commit-Stände hinter dem aktuellen Stand liegen.

Der Installer lädt Tools, Dashboard-Modul und Dashboard-Quellen über feste
Commit-Hashes. Ändert man diese Dateien, kommen die Änderungen erst an, wenn
der jeweilige Hash nachgezogen wird. Dieses Skript vergleicht den gepinnten
Stand mit dem Arbeitsstand und listet Abweichungen auf.

  python3 proxmox/check-pins.py            # Hinweis; Exit-Code 1 nur bei unsicheren Pins
  python3 proxmox/check-pins.py --strict   # Exit-Code 1 bei veralteten Pins

Zusätzlich wird geprüft, dass jeder Pin auf einen Commit von main zeigt.
Ein Pin auf einen Neben-Branch oder einen losen Commit funktioniert nur, bis
der Branch gelöscht oder der Commit von GitHub aufgeräumt wird. In GitHub-PR-CI
wird der synthetische Merge-Commit geprüft, damit Pins aus demselben PR
validiert werden können. Beim Merge müssen die Commits erhalten bleiben;
die Prüfung auf main vor Veröffentlichung bleibt zwingend.

Benötigt die vollständige Historie (in der CI: fetch-depth 0).
"""
import os
import pathlib
import re
import subprocess
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
SRC = REPO / "proxmox" / "src"

# (Beschreibung, Datei mit dem Pin, Regex für den Hash, betroffene Dateien)
PINS = [
    ("Dashboard-Modul (PROXMOX_MODULE_REF)",
     "installer/160-dashboard-module.sh",
     r'PROXMOX_MODULE_REF="([0-9a-f]{40})"',
     ["proxmox/modules/dashboard.sh"]),
    ("Tools (TOOLS_REF)",
     "installer/payloads/100-auto-updater-installer.sh",
     r'TOOLS_REF="([0-9a-f]{40})"',
     None),  # alle Dateien unter proxmox/tools/, die es am Pin gibt
    ("Dashboard-Ansichten-Manager",
     "installer/050-tui-menus.sh",
     r"homeatic/([0-9a-f]{40})/proxmox/tools/proxmox-dashboard-views",
     ["proxmox/tools/proxmox-dashboard-views"]),
    ("Dashboard-Branding bei Installation",
     "dashboard/250-branding.sh",
     r'local ref="([0-9a-f]{40})"',
     ["dashboard/branding-v154.css", "dashboard/branding-v154.js"]),
    ("Dashboard-Quellen (PROXMOX_DASHBOARD_ASSET_REF)",
     "dashboard/030-install.sh",
     r'PROXMOX_DASHBOARD_ASSET_REF="([0-9a-f]{40})"',
     ["dashboard/collector.py", "dashboard/app.py", "dashboard/index.html"]),
]


def git(*args):
    return subprocess.run(["git", "-C", str(REPO), *args], capture_output=True)


def pinned_bytes(sha, path):
    result = git("show", f"{sha}:{path}")
    return result.stdout if result.returncode == 0 else None


def main():
    strict = "--strict" in sys.argv[1:]
    stale = 0
    unsafe = 0
    main_ref = next((ref for ref in ("origin/main", "main")
                     if git("rev-parse", "--verify", "--quiet", ref).returncode == 0), None)
    # A PR is checked at GitHub's synthetic merge commit, not at its head.
    # Require the checked-out merge ref and verify it contains main. This permits
    # a pinned commit in the same PR, but never a loose or unrelated branch commit.
    # Push CI still requires every pin on main; squash/rebase breaks new pins
    # and therefore cannot publish a release.
    tested_ref = main_ref
    if (main_ref and os.environ.get("GITHUB_EVENT_NAME") == "pull_request"
            and re.fullmatch(r"refs/pull/\d+/merge", os.environ.get("GITHUB_REF", ""))
            and git("merge-base", "--is-ancestor", main_ref, "HEAD").returncode == 0):
        tested_ref = "HEAD"
    for label, holder, pattern, files in PINS:
        text = (SRC / holder).read_text(encoding="utf-8")
        match = re.search(pattern, text)
        if not match:
            print(f"[FEHLER] {label}: Pin in {holder} nicht gefunden")
            stale += 1
            continue
        sha = match.group(1)
        if git("cat-file", "-e", f"{sha}^{{commit}}").returncode != 0:
            # Mit vollständiger Historie (fetch-depth 0) heißt das: der Commit
            # hängt an keinem Branch/Tag mehr und kann von GitHub jederzeit
            # aufgeräumt werden. Dann schlagen Downloads von Hosts fehl.
            print(f"[GEFAHR] {label}: Commit {sha[:12]} ist in keinem Branch/Tag enthalten")
            unsafe += 1
            continue
        if tested_ref and git("merge-base", "--is-ancestor", sha, tested_ref).returncode != 0:
            print(f"[GEFAHR] {label}: Commit {sha[:12]} liegt nicht im geprüften main-/Merge-Stand "
                  "(hängt nur an einem Neben-Branch; Löschen des Branches bricht Downloads)")
            unsafe += 1
        if files is None:
            listing = git("ls-tree", "--name-only", sha, "proxmox/tools/").stdout.decode().split()
            files = [f for f in listing if not f.endswith(".md")]
        changed = []
        for path in files:
            current = REPO / path
            old = pinned_bytes(sha, path)
            if old is None or not current.exists() or current.read_bytes() != old:
                changed.append(path)
        if changed:
            stale += 1
            print(f"[VERALTET] {label} = {sha[:12]} ({holder})")
            for path in changed:
                print(f"           geändert seit Pin: {path}")
        else:
            print(f"[OK]     {label} = {sha[:12]}")
    if stale:
        print("\nHinweis: Änderungen an diesen Dateien erreichen Hosts erst, wenn der Pin"
              " nach dem Merge auf einen main-Commit mit dem neuen Stand gesetzt wird.")
    if unsafe:
        print("\nFEHLER: Pins müssen auf Commits von main zeigen (z. B. den Release-Commit),"
              " sonst können Neuinstallationen später fehlschlagen.")
        raise SystemExit(1)
    raise SystemExit(1 if strict and stale else 0)


if __name__ == "__main__":
    main()
