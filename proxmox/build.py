#!/usr/bin/env python3
"""Baut die ausgelieferten Skripte aus den Quellmodulen unter proxmox/src/.

Die Hosts laden weiterhin genau eine Datei (proxmox/proxmox.sh bzw.
proxmox/modules/dashboard.sh). Gepflegt werden aber nur die kleinen
Quellmodule; diese Dateien hier werden daraus erzeugt.

  python3 proxmox/build.py          # erzeugte Dateien neu schreiben
  python3 proxmox/build.py --check  # nur prüfen (CI), nichts schreiben

Regeln:
  * Module werden in Dateinamen-Reihenfolge aneinandergehängt
    (010-…, 020-…). Neue Module mit freier Nummer dazwischen einsortieren.
  * @INSTALLER_VERSION@ wird im Installer durch den Inhalt von
    proxmox/VERSION ersetzt (z. B. V185). Die Versionsnummer wird nur dort
    gepflegt.
  * Eine Zeile, die exakt "#@embed <pfad>" lautet, wird durch den Inhalt
    der Datei ersetzt (Pfad relativ zu proxmox/src/). So liegt eingebettetes
    Python als echte .py-Datei im Repository und bleibt prüfbar.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent
SRC = ROOT / "src"
TARGETS = {
    "installer": ROOT / "proxmox.sh",
    "dashboard": ROOT / "modules" / "dashboard.sh",
}
EMBED = re.compile(r"^#@embed (\S+)\n?$")
VERSION_FILE = ROOT / "VERSION"
PLACEHOLDER = "@INSTALLER_VERSION@"


def installer_version():
    version = VERSION_FILE.read_text(encoding="utf-8").strip()
    if not re.fullmatch(r"V[0-9]+", version):
        raise SystemExit(f"{VERSION_FILE}: ungültige Version {version!r} (erwartet z. B. V185)")
    return version


def render(module_dir):
    parts = sorted(module_dir.glob("[0-9][0-9][0-9]-*.sh"))
    if not parts:
        raise SystemExit(f"Keine Module in {module_dir}")
    out = []
    for part in parts:
        for line in part.read_text(encoding="utf-8").splitlines(keepends=True):
            match = EMBED.match(line)
            if not match:
                out.append(line)
                continue
            embedded = (SRC / match.group(1)).resolve()
            if SRC not in embedded.parents or not embedded.is_file():
                raise SystemExit(f"{part.name}: ungültiges #@embed {match.group(1)}")
            text = embedded.read_text(encoding="utf-8")
            if not text.endswith("\n"):
                raise SystemExit(f"{embedded}: muss mit Zeilenumbruch enden")
            out.append(text)
    text = "".join(out)
    if module_dir.name == "installer":
        if PLACEHOLDER not in text:
            raise SystemExit(f"{module_dir}: {PLACEHOLDER} fehlt")
        text = text.replace(PLACEHOLDER, installer_version())
    elif PLACEHOLDER in text:
        raise SystemExit(f"{module_dir}: {PLACEHOLDER} nur im Installer erlaubt")
    return text


def main():
    check = "--check" in sys.argv[1:]
    stale = []
    for name, target in TARGETS.items():
        content = render(SRC / name)
        current = target.read_text(encoding="utf-8") if target.exists() else None
        if current == content:
            print(f"[OK]     {target.relative_to(ROOT.parent)}")
            continue
        if check:
            stale.append(target.relative_to(ROOT.parent))
            continue
        target.write_text(content, encoding="utf-8")
        print(f"[BUILD]  {target.relative_to(ROOT.parent)}")
    if stale:
        print("FEHLER: erzeugte Dateien passen nicht zu proxmox/src/:")
        for path in stale:
            print(f"  {path}")
        print("Lokal 'python3 proxmox/build.py' ausführen und das Ergebnis mit committen.")
        raise SystemExit(1)


if __name__ == "__main__":
    main()
