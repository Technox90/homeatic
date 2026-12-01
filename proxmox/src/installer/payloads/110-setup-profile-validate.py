import json
import sys
from pathlib import Path

path = Path(sys.argv[1])

try:
    data = json.loads(
        path.read_text(
            encoding="utf-8"
        )
    )
except Exception as exc:
    print(
        f"Ungültiges JSON: {exc}",
        file=sys.stderr,
    )
    raise SystemExit(1)

if data.get("format") != "pve-modular-setup-profile":
    print(
        "Kein gültiges Proxmox-Installer-Setup-Profil.",
        file=sys.stderr,
    )
    raise SystemExit(1)

if int(data.get("version") or 0) != 1:
    print(
        "Nicht unterstützte Setup-Profil-Version.",
        file=sys.stderr,
    )
    raise SystemExit(1)

answers = data.get("answers") or {}

if not isinstance(answers, dict):
    print(
        "Profilfeld 'answers' ist ungültig.",
        file=sys.stderr,
    )
    raise SystemExit(1)

if len(answers) > 500:
    print(
        "Setup-Profil enthält zu viele Werte.",
        file=sys.stderr,
    )
    raise SystemExit(1)

for key, value in answers.items():
    if not isinstance(key, str):
        raise SystemExit(1)

    if not isinstance(value, (str, int, float, bool)):
        print(
            f"Ungültiger Wert bei: {key}",
            file=sys.stderr,
        )
        raise SystemExit(1)

print("OK")
