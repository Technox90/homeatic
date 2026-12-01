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
except Exception:
    print("Ungültiges Profil")
    raise SystemExit

created = str(
    data.get("created")
    or "-"
)

installer = str(
    data.get("installer_version")
    or "-"
)

selection = data.get(
    "selection"
) or {}

labels = [
    ("INSTALL_DASHBOARD", "Dashboard"),
    ("INSTALL_HA", "HA"),
    ("INSTALL_PAPERLESS", "Paperless"),
    ("INSTALL_PIHOLE", "Pi-hole"),
    ("INSTALL_NETALERTX", "NetAlertX"),
    ("INSTALL_OS", "OS"),
    ("INSTALL_PBS", "PBS"),
    ("INSTALL_PULSE", "Pulse"),
    ("INSTALL_PVEUPS", "PVE-UPS"),
    ("INSTALL_SEMAPHORE", "Semaphore"),
    ("INSTALL_POCKETID", "Pocket ID"),
    ("INSTALL_PROMETHEUS", "Prometheus"),
    ("INSTALL_PVE_EXPORTER", "PVE Exporter"),
    ("INSTALL_GRAFANA", "Grafana"),
    ("INSTALL_CROWDSEC", "CrowdSec"),
    ("INSTALL_PANGOLIN", "Pangolin"),
    ("INSTALL_NEWT", "Newt"),
    ("INSTALL_GATUS", "Gatus"),
    ("INSTALL_HOMEPAGE", "Homepage"),
    ("INSTALL_NPM", "NPM"),
    ("INSTALL_EMQX", "EMQX"),
]

selected = [
    label
    for key, label in labels
    if int(selection.get(key) or 0) == 1
]

summary = ", ".join(
    selected[:5]
)

if len(selected) > 5:
    summary += ", …"

if not summary:
    summary = "nur Werte"

print(
    f"{created} · {installer} · {summary}"
)
