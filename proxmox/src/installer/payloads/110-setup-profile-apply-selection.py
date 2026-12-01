import json
import sys
from pathlib import Path

data = json.loads(
    Path(sys.argv[1]).read_text(
        encoding="utf-8"
    )
)

selection = data.get(
    "selection"
) or {}

allowed = {
    "INSTALL_DASHBOARD",
    "INSTALL_HA",
    "INSTALL_PAPERLESS",
    "INSTALL_PIHOLE",
    "INSTALL_NETALERTX",
    "INSTALL_OS",
    "INSTALL_UPTIME",
    "INSTALL_VAULTWARDEN",
    "INSTALL_CADDY",
    "INSTALL_STIRLING",
    "INSTALL_NTFY",
    "INSTALL_FORGEJO",
    "INSTALL_SYNCTHING",
    "INSTALL_SPEEDTEST",
    "INSTALL_SCRUTINY",
    "INSTALL_MEALIE",
    "INSTALL_KITCHENOWL",
    "INSTALL_PBS",
    "INSTALL_PULSE",
    "INSTALL_PVEUPS",
    "INSTALL_SEMAPHORE",
    "INSTALL_POCKETID",
    "INSTALL_PROMETHEUS",
    "INSTALL_PVE_EXPORTER",
    "INSTALL_GRAFANA",
    "INSTALL_CROWDSEC",
    "INSTALL_PANGOLIN",
    "INSTALL_NEWT",
    "INSTALL_GATUS",
    "INSTALL_HOMEPAGE",
    "INSTALL_NPM",
    "INSTALL_EMQX",
    "OS_DISTRO",
    "OS_MODE",
}

for key, value in selection.items():
    if key not in allowed:
        continue

    if key.startswith("INSTALL_"):
        value = 1 if int(value or 0) == 1 else 0

    print(
        key,
        value,
        sep="\t",
    )
