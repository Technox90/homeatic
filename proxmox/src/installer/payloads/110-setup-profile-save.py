import base64
import json
import os
import sys
from datetime import datetime
from pathlib import Path

capture_file = Path(
    sys.argv[1]
)

target = Path(
    sys.argv[2]
)

history = Path(
    sys.argv[3]
) if sys.argv[3] else None

answers = {}

active = os.environ.get(
    "ACTIVE_PROFILE",
    "",
).strip()

if active:
    active_path = Path(
        active
    )

    try:
        old = json.loads(
            active_path.read_text(
                encoding="utf-8"
            )
        )

        if (
            old.get("format")
            == "pve-modular-setup-profile"
            and isinstance(
                old.get("answers"),
                dict,
            )
        ):
            answers.update(
                {
                    str(key): str(value)
                    for key, value
                    in old["answers"].items()
                }
            )
    except Exception:
        pass

if capture_file.is_file():
    for line in capture_file.read_text(
        encoding="utf-8",
        errors="replace",
    ).splitlines():
        try:
            key_b64, value_b64 = line.split(
                "\t",
                1,
            )

            key = base64.b64decode(
                key_b64
            ).decode("utf-8")

            value = base64.b64decode(
                value_b64
            ).decode("utf-8")

            answers[key] = value
        except Exception:
            continue

flags = [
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
]

selection = {
    key: 1
    if int(
        os.environ.get(
            key,
            "0",
        )
        or 0
    ) == 1
    else 0
    for key in flags
}

os_distro = os.environ.get(
    "OS_DISTRO",
    "",
)

os_mode = os.environ.get(
    "OS_MODE",
    "",
)

if os_distro in {
    "win11",
    "win10",
    "debian",
    "ubuntu",
    "mint",
}:
    selection["OS_DISTRO"] = os_distro

if os_mode in {
    "desktop",
    "headless",
}:
    selection["OS_MODE"] = os_mode

payload = {
    "format": "pve-modular-setup-profile",
    "version": 1,
    "installer_version": "@INSTALLER_VERSION@",
    "created": datetime.now().strftime(
        "%d.%m.%Y %H:%M:%S"
    ),
    "host": os.uname().nodename,
    "selection": selection,
    "answers": answers,
    "secrets_saved": False,
    "note": (
        "Passwörter, Tokens, Sicherheitscodes und Webhook-Secrets "
        "werden absichtlich nicht gespeichert."
    ),
}

content = json.dumps(
    payload,
    ensure_ascii=False,
    indent=2,
) + "\n"

target.parent.mkdir(
    parents=True,
    exist_ok=True,
)

tmp = target.with_suffix(
    ".tmp"
)

tmp.write_text(
    content,
    encoding="utf-8",
)

tmp.chmod(0o600)
tmp.replace(
    target
)

if history is not None:
    history.parent.mkdir(
        parents=True,
        exist_ok=True,
    )

    history.write_text(
        content,
        encoding="utf-8",
    )

    history.chmod(0o600)
