from __future__ import annotations

import os
import re
from pathlib import Path

suite = os.environ.get("PROXMOX_PVE_SUITE", "trixie").strip() or "trixie"
ceph_active = os.environ.get("PROXMOX_CEPH_ACTIVE", "0") == "1"
apt_dir = Path("/etc/apt")
sources_dir = apt_dir / "sources.list.d"
target = sources_dir / "proxmox.sources"

sources_dir.mkdir(parents=True, exist_ok=True)


def set_deb822_enabled_no(stanza: str) -> str:
    lines = stanza.splitlines()
    found = False
    out: list[str] = []
    for line in lines:
        if re.match(r"^\s*Enabled\s*:", line, re.I):
            out.append("Enabled: no")
            found = True
        else:
            out.append(line)
    if not found:
        out.append("Enabled: no")
    return "\n".join(out)


def normalize_sources_file(path: Path) -> None:
    try:
        text = path.read_text(encoding="utf-8")
    except (OSError, UnicodeError):
        return

    stanzas = re.split(r"\n\s*\n", text.strip()) if text.strip() else []
    changed = False
    out: list[str] = []

    for stanza in stanzas:
        original = stanza
        low = stanza.lower()

        # PVE: alle bisherigen Kanäle deaktivieren. Die gewünschte einzelne
        # No-Subscription-Quelle wird anschließend deterministisch neu erzeugt.
        if "/debian/pve" in low or re.search(
            r"(?im)^\s*components\s*:.*\b(?:pve-enterprise|pve-no-subscription|pve-test)\b",
            stanza,
        ):
            stanza = set_deb822_enabled_no(stanza)

        # Ceph nur dann umschreiben, wenn Ceph auf diesem Host wirklich aktiv
        # konfiguriert ist. Andernfalls wird der Absatz deaktiviert und später
        # zusätzlich vom vorhandenen Ceph-Cleanup behandelt.
        if "/debian/ceph-" in low and "proxmox.com" in low:
            if ceph_active:
                stanza = re.sub(
                    r"https?://enterprise\.proxmox\.com/debian/(ceph-[^\s]+)",
                    r"http://download.proxmox.com/debian/\1",
                    stanza,
                    flags=re.I,
                )
                stanza = re.sub(
                    r"(?im)^(\s*Components\s*:\s*)enterprise(\s*)$",
                    r"\1no-subscription\2",
                    stanza,
                )
                # Falls der Absatz zuvor explizit deaktiviert war, respektieren
                # wir das. Nur Enterprise -> No-Subscription wird umgestellt.
            else:
                stanza = set_deb822_enabled_no(stanza)

        if stanza != original:
            changed = True
        out.append(stanza)

    new_text = "\n\n".join(out)
    if new_text:
        new_text += "\n"

    if changed:
        path.write_text(new_text, encoding="utf-8")


def normalize_list_file(path: Path) -> None:
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except (OSError, UnicodeError):
        return

    changed = False
    out: list[str] = []

    for line in lines:
        stripped = line.lstrip()
        low = stripped.lower()

        if stripped.startswith("#") or not re.match(r"^deb(?:-src)?\s+", stripped, re.I):
            out.append(line)
            continue

        # Alte PVE enterprise/no-subscription/test-Zeilen abschalten. Damit
        # existiert anschließend nur unsere Deb822-No-Subscription-Quelle.
        if "/debian/pve" in low and "proxmox.com" in low:
            out.append("# PROXMOX V109 deaktiviert: " + line)
            changed = True
            continue

        if "/debian/ceph-" in low and "proxmox.com" in low:
            if ceph_active:
                new = re.sub(
                    r"https?://enterprise\.proxmox\.com/debian/(ceph-[^\s]+)",
                    r"http://download.proxmox.com/debian/\1",
                    line,
                    flags=re.I,
                )
                new = re.sub(r"\s+enterprise\s*$", " no-subscription", new, flags=re.I)
                out.append(new)
                changed = changed or new != line
            else:
                out.append("# PROXMOX V109 unbenutztes Ceph-Repo deaktiviert: " + line)
                changed = True
            continue

        out.append(line)

    if changed:
        path.write_text("\n".join(out) + "\n", encoding="utf-8")


# Alle Deb822-Dateien außer der offiziellen Ziel-Datei normalisieren.
# Die Ziel-Datei wird anschließend separat behandelt, damit eventuell darin
# enthaltene Nicht-PVE-Stanzas (z. B. Ceph) nicht verloren gehen.
for path in sorted(apt_dir.rglob("*.sources")):
    if path == target:
        continue
    normalize_sources_file(path)

# Legacy .list-Dateien sowie /etc/apt/sources.list normalisieren.
legacy_files = list(sorted(apt_dir.rglob("*.list")))
main_list = apt_dir / "sources.list"
if main_list.exists() and main_list not in legacy_files:
    legacy_files.append(main_list)

for path in legacy_files:
    normalize_list_file(path)

# Vorhandene proxmox.sources kann theoretisch mehrere Stanzas enthalten.
# Nur alte PVE-Stanzas werden entfernt; andere Quellen bleiben erhalten.
kept_target_stanzas: list[str] = []
if target.exists():
    try:
        target_text = target.read_text(encoding="utf-8")
    except (OSError, UnicodeError):
        target_text = ""

    for stanza in re.split(r"\n\s*\n", target_text.strip()) if target_text.strip() else []:
        low = stanza.lower()

        is_pve = (
            "/debian/pve" in low
            or re.search(
                r"(?im)^\s*components\s*:.*\b(?:pve-enterprise|pve-no-subscription|pve-test)\b",
                stanza,
            )
        )
        if is_pve:
            continue

        # Falls ausnahmsweise eine Ceph-Quelle in proxmox.sources steckt,
        # behandeln wir sie genauso wie in anderen Deb822-Dateien.
        if "/debian/ceph-" in low and "proxmox.com" in low:
            if ceph_active:
                stanza = re.sub(
                    r"https?://enterprise\.proxmox\.com/debian/(ceph-[^\s]+)",
                    r"http://download.proxmox.com/debian/\1",
                    stanza,
                    flags=re.I,
                )
                stanza = re.sub(
                    r"(?im)^(\s*Components\s*:\s*)enterprise(\s*)$",
                    r"\1no-subscription\2",
                    stanza,
                )
            else:
                stanza = set_deb822_enabled_no(stanza)

        kept_target_stanzas.append(stanza)

# Offizielle PVE-No-Subscription-Deb822-Struktur. Suite wird aus os-release
# genommen, damit derselbe Installer nicht hart an einen Codenamen gebunden ist.
pve_no_subscription_stanza = (
    "Types: deb\n"
    "URIs: http://download.proxmox.com/debian/pve\n"
    f"Suites: {suite}\n"
    "Components: pve-no-subscription\n"
    "Signed-By: /usr/share/keyrings/proxmox-archive-keyring.gpg"
)

kept_target_stanzas.append(pve_no_subscription_stanza)
target.write_text(
    "\n\n".join(kept_target_stanzas) + "\n",
    encoding="utf-8",
)
