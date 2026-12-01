#!/usr/bin/env bash
set -Eeuo pipefail

STAMP="$(date +%d-%m-%H-%M)"
LOGFILE="/home/diagnose/diagnose-dashboard-einstellungen-${STAMP}.txt"

if [[ -e "$LOGFILE" ]]; then
    N=2
    while [[ -e "/home/diagnose/diagnose-dashboard-einstellungen-${STAMP}-${N}.txt" ]]; do
        N=$((N + 1))
    done
    LOGFILE="/home/diagnose/diagnose-dashboard-einstellungen-${STAMP}-${N}.txt"
fi

exec > >(tee -a "$LOGFILE") 2>&1

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root auf dem Proxmox-Host ausführen."
    exit 1
}

APP="/opt/dashboard/app.py"
INDEX="/opt/dashboard/static/index.html"
NGINX_SITE="/etc/nginx/sites-available/pve-sensor-dashboard"
SUDOERS="/etc/sudoers.d/pve-sensor-dashboard"
SETTINGS_DIR="/etc/pve-sensor-dashboard"
SETTINGS_FILE="${SETTINGS_DIR}/ui.json"
SETTINGS_HELPER="/usr/local/sbin/pve-dashboard-settings-helper"
BACKUP="/home/backups/pve-dashboard-settings-backup-$(date +%Y%m%d-%H%M%S)"

[[ -f "$APP" ]] || {
    echo "FEHLER: $APP nicht gefunden."
    exit 1
}

[[ -f "$INDEX" ]] || {
    echo "FEHLER: $INDEX nicht gefunden."
    exit 1
}

[[ -f "$NGINX_SITE" ]] || {
    echo "FEHLER: $NGINX_SITE nicht gefunden."
    exit 1
}

echo "============================================================"
echo " DASHBOARD EINSTELLUNGEN + FARBEN + HTTPS + FAVICON - V4"
echo "============================================================"
echo
echo "Neu:"
echo "  - Webseitenname ändern"
echo "  - Server-Menü-Name ändern"
echo "  - Dashboard-Farben / Farbschema anpassen"
echo "  - Live-Vorschau + Standardfarben wiederherstellen"
echo "  - Favicon hochladen / ersetzen / löschen"
echo "  - Dashboard HTTPS aktivieren"
echo "  - HTTP -> HTTPS Umleitung optional"
echo "  - Menü-Links: HTTP / HTTPS Auswahl"
echo
echo "Log:"
echo "  $LOGFILE"
echo

mkdir -p "$BACKUP" "$SETTINGS_DIR"

cp -a "$APP" "$BACKUP/app.py"
cp -a "$INDEX" "$BACKUP/index.html"
cp -a "$NGINX_SITE" "$BACKUP/nginx-site"
[[ -f "$SUDOERS" ]] && cp -a "$SUDOERS" "$BACKUP/sudoers"
[[ -f "$SETTINGS_FILE" ]] && cp -a "$SETTINGS_FILE" "$BACKUP/ui.json"

export DEBIAN_FRONTEND=noninteractive

if ! command -v openssl >/dev/null 2>&1; then
    apt-get update
    apt-get install -y openssl
fi

DASHBOARD_IP="$(
    ip -4 route get 1.1.1.1 2>/dev/null |
    awk '{
        for(i=1;i<=NF;i++){
            if($i=="src"){
                print $(i+1);
                exit
            }
        }
    }'
)"

DASHBOARD_IP="${DASHBOARD_IP:-$(hostname -I 2>/dev/null | awk '{print $1}')}"
DASHBOARD_IP="${DASHBOARD_IP:-127.0.0.1}"

if [[ ! -s "$SETTINGS_FILE" ]]; then
    DASHBOARD_IP="$DASHBOARD_IP" python3 - "$SETTINGS_FILE" <<'PY'
from pathlib import Path
import json
import os
import sys

path = Path(sys.argv[1])

data = {
    "website_name": "PVE Hardware Monitor",
    "menu_name": "Server-Menü",
    "https_enabled": False,
    "https_redirect": True,
    "https_host": os.environ.get("DASHBOARD_IP", "127.0.0.1"),
    "favicon_url": "",
    "certificate_type": "HTTP",
    "theme_bg": "#08101b",
    "theme_panel": "#101a29",
    "theme_panel2": "#131f31",
    "theme_line": "#28364b",
    "theme_text": "#eef5ff",
    "theme_muted": "#92a4bc",
    "theme_accent": "#64a7ff",
    "theme_accent2": "#9b7cff",
    "theme_good": "#37d996",
    "theme_warn": "#ffbd4a",
    "theme_bad": "#ff5f6d",
}

path.write_text(
    json.dumps(data, ensure_ascii=False, indent=2) + "\n",
    encoding="utf-8",
)
PY
fi

chown root:pve-monitor "$SETTINGS_FILE"
chmod 640 "$SETTINGS_FILE"

cat > "$SETTINGS_HELPER" <<'PYHELPER'
#!/usr/bin/env python3

import base64
import ipaddress
import json
import os
import pwd
import re
import subprocess
import sys
import time
from pathlib import Path

APP_DIR = Path("/opt/dashboard")
STATIC_DIR = APP_DIR / "static"
SETTINGS_DIR = Path("/etc/pve-sensor-dashboard")
SETTINGS_FILE = SETTINGS_DIR / "ui.json"
NGINX_SITE = Path("/etc/nginx/sites-available/pve-sensor-dashboard")
NGINX_ENABLED = Path("/etc/nginx/sites-enabled/pve-sensor-dashboard")
TLS_CERT = SETTINGS_DIR / "dashboard.crt"
TLS_KEY = SETTINGS_DIR / "dashboard.key"
TLS_HOST_FILE = SETTINGS_DIR / "tls-host.txt"
APP_PORT = 9105
MAX_FAVICON_BYTES = 1024 * 1024

HOST_RE = re.compile(
    r"^[A-Za-z0-9](?:[A-Za-z0-9.-]{0,251}[A-Za-z0-9])?$"
)

COLOR_RE = re.compile(r"^#[0-9A-Fa-f]{6}$")

THEME_DEFAULTS = {
    "theme_bg": "#08101b",
    "theme_panel": "#101a29",
    "theme_panel2": "#131f31",
    "theme_line": "#28364b",
    "theme_text": "#eef5ff",
    "theme_muted": "#92a4bc",
    "theme_accent": "#64a7ff",
    "theme_accent2": "#9b7cff",
    "theme_good": "#37d996",
    "theme_warn": "#ffbd4a",
    "theme_bad": "#ff5f6d",
}


def fail(message, code=1):
    print(
        json.dumps({
            "ok": False,
            "error": str(message),
        }),
        flush=True,
    )
    raise SystemExit(code)


def bool_value(value):
    if isinstance(value, bool):
        return value

    return str(value).strip().lower() in (
        "1",
        "true",
        "yes",
        "ja",
        "on",
    )


def valid_color(value, fallback):
    value = str(value or "").strip()

    if not COLOR_RE.fullmatch(value):
        return fallback

    return value.lower()


def current_ip():
    try:
        out = subprocess.check_output(
            ["ip", "-4", "route", "get", "1.1.1.1"],
            text=True,
            timeout=5,
        )

        parts = out.split()

        if "src" in parts:
            return parts[parts.index("src") + 1]
    except Exception:
        pass

    try:
        out = subprocess.check_output(
            ["hostname", "-I"],
            text=True,
            timeout=5,
        ).split()

        if out:
            return out[0]
    except Exception:
        pass

    return "127.0.0.1"


def valid_host(value):
    value = str(value or "").strip()

    if not value:
        return current_ip()

    try:
        ipaddress.ip_address(value)
        return value
    except ValueError:
        pass

    if (
        len(value) > 253
        or not HOST_RE.fullmatch(value)
        or ".." in value
    ):
        fail("HTTPS Hostname/Domain/IP ist ungültig.")

    return value.lower()


def detect_favicon(data):
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        return "png"

    if data.startswith(b"\x00\x00\x01\x00"):
        return "ico"

    if data.startswith(b"\xff\xd8\xff"):
        return "jpg"

    if (
        len(data) >= 12
        and data[0:4] == b"RIFF"
        and data[8:12] == b"WEBP"
    ):
        return "webp"

    sample = data[:512].lstrip().lower()

    if sample.startswith(b"<svg") or b"<svg" in sample:
        return "svg"

    fail(
        "Favicon-Datei wird nicht unterstützt. "
        "Erlaubt: PNG, ICO, SVG, JPG oder WEBP."
    )


def remove_custom_favicons():
    for file in STATIC_DIR.glob("favicon-custom.*"):
        try:
            file.unlink()
        except FileNotFoundError:
            pass


def install_favicon(payload, settings):
    action = str(
        payload.get("favicon_action", "keep")
    ).strip().lower()

    if action == "clear":
        remove_custom_favicons()
        settings["favicon_url"] = ""
        return

    if action != "upload":
        return

    encoded = str(payload.get("favicon_base64", ""))

    if not encoded:
        fail("Favicon-Upload enthält keine Daten.")

    try:
        data = base64.b64decode(encoded, validate=True)
    except Exception:
        fail("Favicon konnte nicht gelesen werden.")

    if not data or len(data) > MAX_FAVICON_BYTES:
        fail("Favicon muss zwischen 1 Byte und 1 MB groß sein.")

    ext = detect_favicon(data)

    STATIC_DIR.mkdir(parents=True, exist_ok=True)
    remove_custom_favicons()

    target = STATIC_DIR / ("favicon-custom." + ext)
    temp = target.with_suffix(target.suffix + ".tmp")

    temp.write_bytes(data)
    os.chmod(temp, 0o644)
    temp.replace(target)

    settings["favicon_url"] = (
        f"/{target.name}?v={int(time.time())}"
    )


def letsencrypt_certificate(host):
    try:
        ipaddress.ip_address(host)
        return None
    except ValueError:
        pass

    live = Path("/etc/letsencrypt/live") / host
    cert = live / "fullchain.pem"
    key = live / "privkey.pem"

    if cert.is_file() and key.is_file():
        return cert, key

    return None


def ensure_self_signed(host, dashboard_ip):
    SETTINGS_DIR.mkdir(parents=True, exist_ok=True)

    try:
        old_host = TLS_HOST_FILE.read_text(
            encoding="utf-8"
        ).strip()
    except Exception:
        old_host = ""

    if (
        TLS_CERT.is_file()
        and TLS_KEY.is_file()
        and old_host == host
    ):
        return TLS_CERT, TLS_KEY

    san = []

    for value in (host, dashboard_ip):
        if not value:
            continue

        try:
            ipaddress.ip_address(value)
            entry = "IP:" + value
        except ValueError:
            entry = "DNS:" + value

        if entry not in san:
            san.append(entry)

    hostname = os.uname().nodename

    if hostname:
        entry = "DNS:" + hostname

        if entry not in san:
            san.append(entry)

    temp_cert = TLS_CERT.with_suffix(".crt.new")
    temp_key = TLS_KEY.with_suffix(".key.new")

    for file in (temp_cert, temp_key):
        try:
            file.unlink()
        except FileNotFoundError:
            pass

    command = [
        "openssl",
        "req",
        "-x509",
        "-nodes",
        "-newkey",
        "rsa:2048",
        "-sha256",
        "-days",
        "825",
        "-keyout",
        str(temp_key),
        "-out",
        str(temp_cert),
        "-subj",
        f"/C=DE/ST=Deutschland/L=HomeLab/O=Proxmox/OU=Proxmox/CN={host}",
        "-addext",
        "subjectAltName=" + ",".join(san),
    ]

    subprocess.run(
        command,
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE,
        text=True,
    )

    os.chmod(temp_key, 0o600)
    os.chmod(temp_cert, 0o644)

    temp_key.replace(TLS_KEY)
    temp_cert.replace(TLS_CERT)

    TLS_HOST_FILE.write_text(
        host + "\n",
        encoding="utf-8",
    )
    os.chmod(TLS_HOST_FILE, 0o600)

    return TLS_CERT, TLS_KEY


def proxy_block():
    return f'''    location / {{
        proxy_pass http://127.0.0.1:{APP_PORT};
        proxy_http_version 1.1;

        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;

        proxy_connect_timeout 5s;
        proxy_read_timeout 30s;
    }}
'''


def nginx_http(host):
    return f'''server {{
    listen 80;
    listen [::]:80;
    server_name {host} _;

    access_log /var/log/nginx/pve-sensor-dashboard.access.log;
    error_log  /var/log/nginx/pve-sensor-dashboard.error.log;

{proxy_block()}}}
'''


def nginx_https(host, cert, key, redirect):
    http_part = f'''server {{
    listen 80;
    listen [::]:80;
    server_name {host} _;

'''

    if redirect:
        http_part += (
            f"    return 301 https://{host}$request_uri;\n"
            "}\n\n"
        )
    else:
        http_part += (
            "    access_log /var/log/nginx/pve-sensor-dashboard.access.log;\n"
            "    error_log  /var/log/nginx/pve-sensor-dashboard.error.log;\n\n"
            + proxy_block()
            + "}\n\n"
        )

    https_part = f'''server {{
    listen 443 ssl;
    listen [::]:443 ssl;
    server_name {host} _;

    ssl_certificate {cert};
    ssl_certificate_key {key};
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_session_cache shared:PVE_DASHBOARD_TLS:10m;
    ssl_session_timeout 1d;

    add_header Strict-Transport-Security "max-age=86400" always;

    access_log /var/log/nginx/pve-sensor-dashboard.ssl.access.log;
    error_log  /var/log/nginx/pve-sensor-dashboard.ssl.error.log;

{proxy_block()}}}
'''

    return http_part + https_part


def port_443_conflict():
    try:
        out = subprocess.check_output(
            ["ss", "-ltnp"],
            text=True,
            stderr=subprocess.DEVNULL,
            timeout=5,
        )
    except Exception:
        return False

    for line in out.splitlines():
        if ":443 " in line or ":443\t" in line:
            if "nginx" not in line:
                return True

    return False


def write_settings(settings):
    SETTINGS_DIR.mkdir(parents=True, exist_ok=True)

    temp = SETTINGS_FILE.with_suffix(".json.tmp")

    temp.write_text(
        json.dumps(
            settings,
            ensure_ascii=False,
            indent=2,
        ) + "\n",
        encoding="utf-8",
    )

    os.chmod(temp, 0o640)
    temp.replace(SETTINGS_FILE)

    try:
        account = pwd.getpwnam("pve-monitor")
        os.chown(
            SETTINGS_FILE,
            0,
            account.pw_gid,
        )
    except Exception:
        pass


def apply(payload):
    website_name = str(
        payload.get(
            "website_name",
            "PVE Hardware Monitor",
        )
    ).strip()

    menu_name = str(
        payload.get(
            "menu_name",
            "Server-Menü",
        )
    ).strip()

    if not website_name:
        fail("Webseitenname darf nicht leer sein.")

    if len(website_name) > 80:
        fail("Webseitenname darf höchstens 80 Zeichen haben.")

    if not menu_name:
        fail("Menüname darf nicht leer sein.")

    if len(menu_name) > 60:
        fail("Menüname darf höchstens 60 Zeichen haben.")

    https_enabled = bool_value(
        payload.get("https_enabled", False)
    )

    https_redirect = bool_value(
        payload.get("https_redirect", True)
    )

    dashboard_ip = current_ip()

    https_host = valid_host(
        payload.get("https_host", dashboard_ip)
    )

    try:
        current = json.loads(
            SETTINGS_FILE.read_text(encoding="utf-8")
        )
    except Exception:
        current = {}

    theme = {}

    for key, default in THEME_DEFAULTS.items():
        theme[key] = valid_color(
            payload.get(
                key,
                current.get(key, default),
            ),
            default,
        )

    settings = {
        "website_name": website_name,
        "menu_name": menu_name,
        "https_enabled": https_enabled,
        "https_redirect": https_redirect,
        "https_host": https_host,
        "favicon_url": str(
            current.get("favicon_url", "")
        ),
        "certificate_type": "HTTP",
        **theme,
    }

    install_favicon(payload, settings)

    certificate_type = "HTTP"

    if https_enabled:
        if port_443_conflict():
            fail(
                "Port 443 wird von einem anderen "
                "Dienst als nginx belegt."
            )

        le = letsencrypt_certificate(https_host)

        if le:
            cert, key = le
            certificate_type = "Let's Encrypt"
        else:
            try:
                cert, key = ensure_self_signed(
                    https_host,
                    dashboard_ip,
                )
            except subprocess.CalledProcessError as exc:
                fail(
                    "Selbstsigniertes Zertifikat konnte "
                    "nicht erzeugt werden: "
                    + (exc.stderr or "").strip()
                )

            certificate_type = "Selbstsigniert"

        nginx = nginx_https(
            https_host,
            cert,
            key,
            https_redirect,
        )
    else:
        nginx = nginx_http(https_host)

    nginx_tmp = NGINX_SITE.with_suffix(".new")

    nginx_tmp.write_text(
        nginx,
        encoding="utf-8",
    )

    os.chmod(nginx_tmp, 0o644)

    old = None

    if NGINX_SITE.exists():
        old = NGINX_SITE.read_bytes()

    nginx_tmp.replace(NGINX_SITE)

    NGINX_ENABLED.parent.mkdir(
        parents=True,
        exist_ok=True,
    )

    if (
        not NGINX_ENABLED.exists()
        and not NGINX_ENABLED.is_symlink()
    ):
        NGINX_ENABLED.symlink_to(NGINX_SITE)

    test = subprocess.run(
        ["nginx", "-t"],
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
    )

    if test.returncode != 0:
        if old is not None:
            NGINX_SITE.write_bytes(old)

        fail(
            "nginx-Konfiguration ungültig: "
            + test.stdout.strip()
        )

    settings["certificate_type"] = certificate_type
    write_settings(settings)

    reload_result = subprocess.run(
        ["systemctl", "reload", "nginx"],
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
    )

    if reload_result.returncode != 0:
        fail(
            "nginx konnte nicht neu geladen werden: "
            + reload_result.stdout.strip()
        )

    url = (
        f"https://{https_host}/"
        if https_enabled
        else f"http://{https_host}/"
    )

    print(
        json.dumps({
            "ok": True,
            "settings": settings,
            "url": url,
            "certificate_type": certificate_type,
        }),
        flush=True,
    )


def main():
    if len(sys.argv) != 2:
        fail("Aufruf: pve-dashboard-settings-helper apply")

    if sys.argv[1] != "apply":
        fail("Ungültige Aktion.")

    raw = sys.stdin.buffer.read(2 * 1024 * 1024)

    if not raw:
        fail("Keine Einstellungsdaten empfangen.")

    try:
        payload = json.loads(raw.decode("utf-8"))
    except Exception:
        fail("Einstellungsdaten sind ungültig.")

    if not isinstance(payload, dict):
        fail("Einstellungsdaten müssen ein Objekt sein.")

    apply(payload)


if __name__ == "__main__":
    main()
PYHELPER

chown root:root "$SETTINGS_HELPER"
chmod 755 "$SETTINGS_HELPER"

SETTINGS_RULE="pve-monitor ALL=(root) NOPASSWD: ${SETTINGS_HELPER} apply"

if [[ -f "$SUDOERS" ]]; then
    grep -Fqx "$SETTINGS_RULE" "$SUDOERS" || \
        echo "$SETTINGS_RULE" >> "$SUDOERS"
else
    cat > "$SUDOERS" <<EOF
$SETTINGS_RULE
EOF
fi

chmod 440 "$SUDOERS"
visudo -cf "$SUDOERS" >/dev/null

python3 - "$APP" "$INDEX" <<'PY'
from pathlib import Path
import re
import sys

app_path = Path(sys.argv[1])
index_path = Path(sys.argv[2])

app = app_path.read_text(encoding="utf-8")
index = index_path.read_text(encoding="utf-8")

print("[INFO] linkUrl:", 'id="linkUrl"' in index)
print("[INFO] editLink:", "function editLink" in index)
print("[INFO] saveLink:", "function saveLink" in index)


def replace_one(text, pattern, replacement, label, flags=re.S):
    new, count = re.subn(
        pattern,
        lambda _m: replacement,
        text,
        count=1,
        flags=flags,
    )

    if count != 1:
        raise SystemExit(
            f"FEHLER: {label} konnte nicht eindeutig gefunden werden."
        )

    return new


if "import base64\n" not in app:
    app = app.replace(
        "import os\n",
        "import base64\nimport os\n",
        1,
    )

if "import json\n" not in app:
    app = app.replace(
        "import base64\n",
        "import base64\nimport json\n",
        1,
    )

if "SETTINGS_HELPER =" not in app:
    anchor = 'POWER_HELPER = "/usr/local/sbin/pve-sensor-powerctl"\n'

    replacement = (
        anchor
        + 'UI_SETTINGS_FILE = Path("/etc/pve-sensor-dashboard/ui.json")\n'
        + 'SETTINGS_HELPER = "/usr/local/sbin/pve-dashboard-settings-helper"\n'
    )

    if anchor not in app:
        raise SystemExit(
            "FEHLER: POWER_HELPER-Anker nicht gefunden."
        )

    app = app.replace(
        anchor,
        replacement,
        1,
    )

settings_api = r'''
def read_ui_settings():
    defaults = {
        "website_name": "PVE Hardware Monitor",
        "menu_name": "Server-Menü",
        "https_enabled": False,
        "https_redirect": True,
        "https_host": "",
        "favicon_url": "",
        "certificate_type": "HTTP",
        "theme_bg": "#08101b",
        "theme_panel": "#101a29",
        "theme_panel2": "#131f31",
        "theme_line": "#28364b",
        "theme_text": "#eef5ff",
        "theme_muted": "#92a4bc",
        "theme_accent": "#64a7ff",
        "theme_accent2": "#9b7cff",
        "theme_good": "#37d996",
        "theme_warn": "#ffbd4a",
        "theme_bad": "#ff5f6d",
    }

    try:
        data = json.loads(
            UI_SETTINGS_FILE.read_text(
                encoding="utf-8"
            )
        )

        if isinstance(data, dict):
            defaults.update(data)
    except Exception:
        pass

    return defaults


@app.get("/api/ui-settings")
def ui_settings_get():
    data = read_ui_settings()

    if not data.get("https_host"):
        data["https_host"] = request.host.split(":", 1)[0]

    return jsonify(data)


@app.post("/api/ui-settings")
def ui_settings_save():
    payload = request.form.to_dict(flat=True)

    allowed, error = verify_control_request(payload)

    if not allowed:
        return error

    website_name = str(
        payload.get("website_name", "")
    ).strip()

    menu_name = str(
        payload.get("menu_name", "")
    ).strip()

    if not website_name:
        return jsonify({
            "error": "Webseitenname fehlt."
        }), 400

    if len(website_name) > 80:
        return jsonify({
            "error": (
                "Webseitenname darf höchstens "
                "80 Zeichen haben."
            )
        }), 400

    if not menu_name:
        return jsonify({
            "error": "Menüname fehlt."
        }), 400

    if len(menu_name) > 60:
        return jsonify({
            "error": (
                "Menüname darf höchstens "
                "60 Zeichen haben."
            )
        }), 400

    helper_payload = {
        "website_name": website_name,
        "menu_name": menu_name,
        "https_enabled": (
            payload.get("https_enabled", "0") == "1"
        ),
        "https_redirect": (
            payload.get("https_redirect", "0") == "1"
        ),
        "https_host": str(
            payload.get("https_host", "")
        ).strip(),
        "favicon_action": str(
            payload.get("favicon_action", "keep")
        ).strip(),
        "theme_bg": str(payload.get("theme_bg", "")).strip(),
        "theme_panel": str(payload.get("theme_panel", "")).strip(),
        "theme_panel2": str(payload.get("theme_panel2", "")).strip(),
        "theme_line": str(payload.get("theme_line", "")).strip(),
        "theme_text": str(payload.get("theme_text", "")).strip(),
        "theme_muted": str(payload.get("theme_muted", "")).strip(),
        "theme_accent": str(payload.get("theme_accent", "")).strip(),
        "theme_accent2": str(payload.get("theme_accent2", "")).strip(),
        "theme_good": str(payload.get("theme_good", "")).strip(),
        "theme_warn": str(payload.get("theme_warn", "")).strip(),
        "theme_bad": str(payload.get("theme_bad", "")).strip(),
    }

    favicon = request.files.get("favicon")

    if favicon and favicon.filename:
        data = favicon.read(1024 * 1024 + 1)

        if len(data) > 1024 * 1024:
            return jsonify({
                "error": "Favicon darf maximal 1 MB groß sein."
            }), 400

        helper_payload["favicon_action"] = "upload"
        helper_payload["favicon_base64"] = base64.b64encode(
            data
        ).decode("ascii")

    try:
        proc = subprocess.run(
            [
                "sudo",
                "-n",
                SETTINGS_HELPER,
                "apply",
            ],
            input=json.dumps(
                helper_payload,
                ensure_ascii=False,
            ),
            text=True,
            capture_output=True,
            timeout=45,
        )
    except subprocess.TimeoutExpired:
        return jsonify({
            "error": "Dashboard-Einstellungen Timeout."
        }), 504

    raw = proc.stdout.strip() or proc.stderr.strip()

    try:
        result = json.loads(raw.splitlines()[-1])
    except Exception:
        result = {
            "ok": False,
            "error": raw or (
                "Einstellungen konnten nicht gespeichert werden."
            ),
        }

    if (
        proc.returncode != 0
        or not result.get("ok")
    ):
        return jsonify({
            "error": result.get(
                "error",
                "Einstellungen konnten nicht gespeichert werden.",
            )
        }), 500

    clear_failures(client_ip())

    return jsonify(result)


'''

if '@app.get("/api/ui-settings")' not in app:
    anchor = '@app.get("/api/current")'

    if anchor not in app:
        raise SystemExit(
            "FEHLER: /api/current-Anker nicht gefunden."
        )

    app = app.replace(
        anchor,
        settings_api + anchor,
        1,
    )

index = index.replace(
    "<title>PVE Hardware Monitor</title>",
    '<title id="pageTitle">PVE Hardware Monitor</title>',
    1,
)

index = index.replace(
    "<h1>PVE Hardware Monitor</h1>",
    '<h1 id="websiteTitle">PVE Hardware Monitor</h1>',
    1,
)

index = index.replace(
    "<strong>Server-Menü</strong>",
    '<strong id="navMenuTitle">Server-Menü</strong>',
    1,
)

settings_button = (
    '<button class="navManage" '
    'onclick="openDashboardSettings()">'
    '🎨 Dashboard anpassen</button>'
)

if settings_button not in index:
    anchor = (
        '<button class="navManage" '
        'onclick="openLinkManager()">'
        '⚙ Dienste verwalten</button>'
    )

    if anchor not in index:
        raise SystemExit(
            "FEHLER: Dienste-verwalten-Button nicht gefunden."
        )

    index = index.replace(
        anchor,
        anchor + "\n  " + settings_button,
        1,
    )

if 'id="linkProtocol"' not in index:
    protocol_wrap = r'''      <div id="menuProtocolWrap">
        <label for="linkProtocol">Protokoll</label>
        <select id="linkProtocol">
          <option value="http">HTTP</option>
          <option value="https">HTTPS</option>
        </select>
      </div>

'''

    # Unterschiedliche Dashboard-Versionen formatieren das URL-Feld
    # unterschiedlich. Deshalb nicht auf einen exakten HTML-String prüfen,
    # sondern den kompletten DIV-Block suchen, der id="linkUrl" enthält.
    url_block_pattern = re.compile(
        r'(?P<indent>^[ \t]*)'
        r'<div\b[^>]*>\s*'
        r'<label\b[^>]*for=["\']linkUrl["\'][^>]*>.*?</label>\s*'
        r'<input\b(?=[^>]*\bid=["\']linkUrl["\'])[^>]*>\s*'
        r'</div>',
        re.S | re.M | re.I,
    )

    match = url_block_pattern.search(index)

    if not match:
        # Fallback: wenigstens direkt vor dem konkreten linkUrl-Input
        # ein eigenes Protokollfeld einsetzen.
        input_pattern = re.compile(
            r'(?P<indent>^[ \t]*)'
            r'(?=<input\b(?=[^>]*\bid=["\']linkUrl["\'])[^>]*>)',
            re.M | re.I,
        )

        input_match = input_pattern.search(index)

        if not input_match:
            raise SystemExit(
                'FEHLER: Das Feld id="linkUrl" wurde im Menü-Editor '
                'nicht gefunden. Bitte zuerst den Menü-Editor V4 installieren.'
            )

        indent = input_match.group("indent")
        fallback = (
            indent + '<div id="menuProtocolWrap">\n'
            + indent + '  <label for="linkProtocol">Protokoll</label>\n'
            + indent + '  <select id="linkProtocol">\n'
            + indent + '    <option value="http">HTTP</option>\n'
            + indent + '    <option value="https">HTTPS</option>\n'
            + indent + '  </select>\n'
            + indent + '</div>\n\n'
        )

        index = (
            index[:input_match.start()]
            + fallback
            + index[input_match.start():]
        )
    else:
        original = match.group(0)
        indent = match.group("indent")

        protocol_indented = "\n".join(
            indent + line if line else ""
            for line in protocol_wrap.strip("\n").splitlines()
        )

        index = (
            index[:match.start()]
            + protocol_indented
            + "\n\n"
            + original
            + index[match.end():]
        )

settings_css = r'''
/* PVE_DASHBOARD_SETTINGS_V2 */
.settingsPreview{
  display:flex;
  align-items:center;
  gap:12px;
  min-height:54px;
  padding:9px 10px;
  border:1px solid #35465e;
  border-radius:10px;
  background:#09111c;
}
.settingsPreview img{
  width:36px;
  height:36px;
  object-fit:contain;
  border-radius:7px;
  background:#101a29;
}
.settingsPreview span{
  color:var(--muted);
  font-size:12px;
}
.checkRow{
  display:flex;
  align-items:center;
  gap:9px;
  min-height:42px;
}
.checkRow input[type="checkbox"]{
  width:auto;
  margin:0;
  accent-color:#64a7ff;
}
.checkRow label{
  margin:0;
  cursor:pointer;
}
.settingsNote{
  padding:10px 12px;
  border:1px solid #35465e;
  border-radius:10px;
  background:#0b1420;
  color:var(--muted);
  font-size:11px;
  line-height:1.5;
}
.settingsUrl{
  color:var(--accent);
  word-break:break-all;
}
.settingsDialog{
  width:min(820px,100%);
  max-height:90vh;
  overflow:auto;
}
.themeSectionHead{
  display:flex;
  align-items:center;
  justify-content:space-between;
  gap:12px;
  margin:4px 0 8px;
}
.themeSectionHead strong{
  font-size:13px;
}
.themeSectionHead span{
  display:block;
  margin-top:3px;
  color:var(--muted);
  font-size:11px;
}
.themeReset{
  white-space:nowrap;
  padding:7px 10px;
  font-size:11px;
}
.themeGrid{
  display:grid;
  grid-template-columns:repeat(3,minmax(0,1fr));
  gap:8px;
}
.themeColor{
  display:flex;
  align-items:center;
  justify-content:space-between;
  gap:8px;
  padding:8px 9px;
  border:1px solid var(--line);
  border-radius:10px;
  background:var(--panel2);
}
.themeColor label{
  margin:0;
  font-size:11px;
}
.themeColor input[type="color"]{
  width:48px;
  min-width:48px;
  height:34px;
  margin:0;
  padding:2px;
  border:1px solid var(--line);
  border-radius:8px;
  background:var(--panel);
  cursor:pointer;
}
.themeColor input[type="color"]::-webkit-color-swatch-wrapper{
  padding:0;
}
.themeColor input[type="color"]::-webkit-color-swatch{
  border:0;
  border-radius:5px;
}
.themeHint{
  margin-top:8px;
  color:var(--muted);
  font-size:11px;
  line-height:1.45;
}
body{
  background:var(--bg);
}
.live,
.chart,
.note,
.dialog,
.linkList,
.settingsPreview,
.settingsNote{
  background:var(--panel);
}
.card{
  background:linear-gradient(155deg,var(--panel2),var(--panel));
}
button,
.dialog input,
.dialog select{
  background:var(--panel2);
  color:var(--text);
  border-color:var(--line);
}
.sideNav{
  background:linear-gradient(180deg,var(--panel2),var(--bg));
  border-right-color:var(--line);
}
.menuBtn{
  border-color:var(--accent);
  color:var(--accent);
}
.navManage{
  border-color:var(--accent2);
}
.navIcon{
  background:var(--panel2);
  border-color:var(--line);
}
.navLink:hover{
  background:var(--panel2);
  border-color:var(--line);
}
.linkRow{
  border-bottom-color:var(--line);
}
.ranges button.active{
  background:var(--accent);
  border-color:var(--accent);
  color:var(--bg);
}
.checkRow input[type="checkbox"]{
  accent-color:var(--accent);
}
.msg.err{
  color:var(--bad);
}
.msg.ok{
  color:var(--good);
}
@media(max-width:760px){
  .themeGrid{
    grid-template-columns:repeat(2,minmax(0,1fr));
  }
}
'''

if "/* PVE_DASHBOARD_SETTINGS_V2 */" not in index:
    if "</style>" not in index:
        raise SystemExit("FEHLER: </style> nicht gefunden.")

    index = index.replace(
        "</style>",
        settings_css + "\n</style>",
        1,
    )

settings_modal = r'''
<div class="modal" id="settingsModal">
  <div class="dialog linkDialog settingsDialog">
    <h2>Dashboard anpassen</h2>

    <p>
      Webseitenname, Menüname, Farben, Favicon und HTTPS
      zentral einstellen.
    </p>

    <div class="formGrid">
      <div>
        <label for="websiteName">Webseitenname</label>
        <input
          id="websiteName"
          type="text"
          maxlength="80"
          placeholder="PVE Hardware Monitor"
        >
      </div>

      <div>
        <label for="menuName">Name des Server-Menüs</label>
        <input
          id="menuName"
          type="text"
          maxlength="60"
          placeholder="Server-Menü"
        >
      </div>

      <div class="full">
        <div class="themeSectionHead">
          <div>
            <strong>Farbschema</strong>
            <span>
              Farben werden sofort als Vorschau angezeigt.
            </span>
          </div>

          <button
            type="button"
            class="themeReset"
            onclick="resetThemeColors()"
          >
            Standardfarben
          </button>
        </div>

        <div class="themeGrid">
          <div class="themeColor">
            <label for="themeBg">Hintergrund</label>
            <input id="themeBg" type="color" value="#08101b" oninput="previewThemeColors()">
          </div>
          <div class="themeColor">
            <label for="themePanel">Panel dunkel</label>
            <input id="themePanel" type="color" value="#101a29" oninput="previewThemeColors()">
          </div>
          <div class="themeColor">
            <label for="themePanel2">Panel hell</label>
            <input id="themePanel2" type="color" value="#131f31" oninput="previewThemeColors()">
          </div>
          <div class="themeColor">
            <label for="themeLine">Linien / Rahmen</label>
            <input id="themeLine" type="color" value="#28364b" oninput="previewThemeColors()">
          </div>
          <div class="themeColor">
            <label for="themeText">Text</label>
            <input id="themeText" type="color" value="#eef5ff" oninput="previewThemeColors()">
          </div>
          <div class="themeColor">
            <label for="themeMuted">Sekundärtext</label>
            <input id="themeMuted" type="color" value="#92a4bc" oninput="previewThemeColors()">
          </div>
          <div class="themeColor">
            <label for="themeAccent">Akzent</label>
            <input id="themeAccent" type="color" value="#64a7ff" oninput="previewThemeColors()">
          </div>
          <div class="themeColor">
            <label for="themeAccent2">Akzent 2</label>
            <input id="themeAccent2" type="color" value="#9b7cff" oninput="previewThemeColors()">
          </div>
          <div class="themeColor">
            <label for="themeGood">OK</label>
            <input id="themeGood" type="color" value="#37d996" oninput="previewThemeColors()">
          </div>
          <div class="themeColor">
            <label for="themeWarn">Warnung</label>
            <input id="themeWarn" type="color" value="#ffbd4a" oninput="previewThemeColors()">
          </div>
          <div class="themeColor">
            <label for="themeBad">Fehler</label>
            <input id="themeBad" type="color" value="#ff5f6d" oninput="previewThemeColors()">
          </div>
        </div>

        <div class="themeHint">
          Die Vorschau ist erst nach „Einstellungen speichern“
          dauerhaft. „Schließen“ verwirft nicht gespeicherte Farben.
        </div>
      </div>

      <div class="full">
        <label for="faviconFile">Favicon hochladen</label>
        <input
          id="faviconFile"
          type="file"
          accept=".png,.ico,.svg,.jpg,.jpeg,.webp,image/png,image/x-icon,image/svg+xml,image/jpeg,image/webp"
          onchange="previewFavicon()"
        >
      </div>

      <div class="full">
        <div class="settingsPreview">
          <img
            id="faviconPreview"
            alt="Favicon"
            style="display:none"
          >
          <span id="faviconInfo">
            Kein eigenes Favicon gesetzt.
          </span>
        </div>
      </div>

      <div class="full">
        <div class="checkRow">
          <input
            id="faviconClear"
            type="checkbox"
          >
          <label for="faviconClear">
            Eigenes Favicon löschen
          </label>
        </div>
      </div>

      <div class="full">
        <div class="checkRow">
          <input
            id="httpsEnabled"
            type="checkbox"
            onchange="updateHttpsSettingsForm()"
          >
          <label for="httpsEnabled">
            HTTPS für dieses Dashboard aktivieren
          </label>
        </div>
      </div>

      <div id="httpsHostWrap">
        <label for="httpsHost">
          HTTPS Hostname / Domain / IP
        </label>
        <input
          id="httpsHost"
          type="text"
          maxlength="253"
          placeholder="192.168.178.100 oder dashboard.local"
        >
      </div>

      <div id="httpsRedirectWrap">
        <div class="checkRow">
          <input
            id="httpsRedirect"
            type="checkbox"
            checked
          >
          <label for="httpsRedirect">
            HTTP automatisch auf HTTPS umleiten
          </label>
        </div>
      </div>

      <div class="full">
        <div class="settingsNote">
          HTTPS verwendet automatisch ein vorhandenes
          Let's-Encrypt-Zertifikat für die eingetragene Domain.
          Ist keines vorhanden, wird ein selbstsigniertes Zertifikat
          erzeugt. Bei einem selbstsignierten Zertifikat zeigt der
          Browser zunächst eine Zertifikatswarnung.
        </div>
      </div>

      <div>
        <label for="settingsCode">Sicherheitscode</label>
        <input
          id="settingsCode"
          type="password"
          autocomplete="off"
          placeholder="Dashboard-Steuer-Code"
        >
      </div>

      <div class="full">
        <div id="settingsMsg" class="msg"></div>
      </div>
    </div>

    <div class="modalButtons">
      <button onclick="closeDashboardSettings()">
        Schließen
      </button>

      <button
        id="settingsSave"
        onclick="saveDashboardSettings()"
      >
        Einstellungen speichern
      </button>
    </div>
  </div>
</div>

'''

if 'id="settingsModal"' not in index:
    anchor = '<div class="modal" id="modal">\n'

    if anchor not in index:
        raise SystemExit(
            "FEHLER: Power-Modal-Anker nicht gefunden."
        )

    index = index.replace(
        anchor,
        settings_modal + anchor,
        1,
    )

settings_js = r'''
let uiSettings={};

const THEME_DEFAULTS={
  theme_bg:'#08101b',
  theme_panel:'#101a29',
  theme_panel2:'#131f31',
  theme_line:'#28364b',
  theme_text:'#eef5ff',
  theme_muted:'#92a4bc',
  theme_accent:'#64a7ff',
  theme_accent2:'#9b7cff',
  theme_good:'#37d996',
  theme_warn:'#ffbd4a',
  theme_bad:'#ff5f6d'
};

const THEME_VARS={
  theme_bg:'--bg',
  theme_panel:'--panel',
  theme_panel2:'--panel2',
  theme_line:'--line',
  theme_text:'--text',
  theme_muted:'--muted',
  theme_accent:'--accent',
  theme_accent2:'--accent2',
  theme_good:'--good',
  theme_warn:'--warn',
  theme_bad:'--bad'
};

const THEME_FIELDS={
  theme_bg:'themeBg',
  theme_panel:'themePanel',
  theme_panel2:'themePanel2',
  theme_line:'themeLine',
  theme_text:'themeText',
  theme_muted:'themeMuted',
  theme_accent:'themeAccent',
  theme_accent2:'themeAccent2',
  theme_good:'themeGood',
  theme_warn:'themeWarn',
  theme_bad:'themeBad'
};

function validThemeColor(value,fallback){
  const color=String(value||'').trim();

  return /^#[0-9a-f]{6}$/i.test(color)
    ? color.toLowerCase()
    : fallback;
}

function applyThemeColors(settings){
  const root=document.documentElement;

  Object.entries(THEME_VARS).forEach(([key,cssVar])=>{
    root.style.setProperty(
      cssVar,
      validThemeColor(
        settings?.[key],
        THEME_DEFAULTS[key]
      )
    );
  });
}

function fillThemeInputs(settings){
  Object.entries(THEME_FIELDS).forEach(([key,id])=>{
    const el=$(id);

    if(el){
      el.value=validThemeColor(
        settings?.[key],
        THEME_DEFAULTS[key]
      );
    }
  });
}

function themeFromInputs(){
  const theme={};

  Object.entries(THEME_FIELDS).forEach(([key,id])=>{
    theme[key]=validThemeColor(
      $(id)?.value,
      THEME_DEFAULTS[key]
    );
  });

  return theme;
}

function previewThemeColors(){
  applyThemeColors(themeFromInputs());
}

function resetThemeColors(){
  fillThemeInputs(THEME_DEFAULTS);
  previewThemeColors();
}

function ensureFaviconLink(){
  let link=document.querySelector(
    'link[data-dashboard-favicon="1"]'
  );

  if(!link){
    link=document.createElement('link');
    link.rel='icon';
    link.dataset.dashboardFavicon='1';
    document.head.appendChild(link);
  }

  return link;
}

function applyUiSettings(settings){
  uiSettings=settings||{};

  const website=
    uiSettings.website_name
    || 'PVE Hardware Monitor';

  const menu=
    uiSettings.menu_name
    || 'Server-Menü';

  document.title=website;

  if($('websiteTitle')){
    $('websiteTitle').textContent=website;
  }

  if($('navMenuTitle')){
    $('navMenuTitle').textContent=menu;
  }

  applyThemeColors(uiSettings);

  const favicon=ensureFaviconLink();

  if(uiSettings.favicon_url){
    favicon.href=uiSettings.favicon_url;
  }else{
    favicon.removeAttribute('href');
  }
}

async function loadUiSettings(){
  try{
    const settings=await getJSON('/api/ui-settings');
    applyUiSettings(settings);
    return settings;
  }catch(e){
    console.error('Dashboard-Einstellungen:',e);
    return uiSettings;
  }
}

function updateHttpsSettingsForm(){
  const enabled=$('httpsEnabled').checked;

  $('httpsHostWrap').classList.toggle(
    'menuFormHidden',
    !enabled
  );

  $('httpsRedirectWrap').classList.toggle(
    'menuFormHidden',
    !enabled
  );
}

function setFaviconPreview(url){
  const img=$('faviconPreview');
  const info=$('faviconInfo');

  if(url){
    img.src=url;
    img.style.display='';
    info.textContent='Aktuelles eigenes Favicon';
  }else{
    img.removeAttribute('src');
    img.style.display='none';
    info.textContent='Kein eigenes Favicon gesetzt.';
  }
}

function previewFavicon(){
  const file=$('faviconFile').files?.[0];

  if(!file){
    setFaviconPreview(uiSettings.favicon_url||'');
    return;
  }

  if(file.size>1024*1024){
    $('settingsMsg').textContent=
      'Favicon darf maximal 1 MB groß sein.';
    $('settingsMsg').className='msg err';
    $('faviconFile').value='';
    return;
  }

  const url=URL.createObjectURL(file);
  setFaviconPreview(url);

  $('faviconInfo').textContent=
    `${file.name} · ${Math.ceil(file.size/1024)} KB`;

  $('faviconClear').checked=false;
}

async function openDashboardSettings(){
  closeNav();

  const settings=await loadUiSettings();

  $('websiteName').value=
    settings.website_name
    || 'PVE Hardware Monitor';

  $('menuName').value=
    settings.menu_name
    || 'Server-Menü';

  $('httpsEnabled').checked=
    !!settings.https_enabled;

  $('httpsRedirect').checked=
    settings.https_redirect!==false;

  $('httpsHost').value=
    settings.https_host
    || location.hostname;

  fillThemeInputs(settings);

  $('faviconFile').value='';
  $('faviconClear').checked=false;
  $('settingsCode').value='';
  $('settingsMsg').textContent='';
  $('settingsMsg').className='msg';

  setFaviconPreview(settings.favicon_url||'');
  updateHttpsSettingsForm();

  $('settingsModal').classList.add('show');

  setTimeout(
    ()=>$('websiteName').focus(),
    80
  );
}

function closeDashboardSettings(){
  applyThemeColors(uiSettings);
  $('settingsModal').classList.remove('show');
}

async function saveDashboardSettings(){
  const websiteName=$('websiteName').value.trim();
  const menuName=$('menuName').value.trim();
  const code=$('settingsCode').value;

  if(!websiteName){
    $('settingsMsg').textContent='Webseitenname fehlt.';
    $('settingsMsg').className='msg err';
    return;
  }

  if(!menuName){
    $('settingsMsg').textContent='Menüname fehlt.';
    $('settingsMsg').className='msg err';
    return;
  }

  if(code.length<6){
    $('settingsMsg').textContent=
      'Bitte den Dashboard-Sicherheitscode eingeben.';
    $('settingsMsg').className='msg err';
    return;
  }

  const form=new FormData();

  form.append('website_name',websiteName);
  form.append('menu_name',menuName);
  form.append(
    'https_enabled',
    $('httpsEnabled').checked ? '1' : '0'
  );
  form.append(
    'https_redirect',
    $('httpsRedirect').checked ? '1' : '0'
  );
  form.append(
    'https_host',
    $('httpsHost').value.trim()
  );
  form.append('code',code);

  const theme=themeFromInputs();

  Object.entries(theme).forEach(([key,value])=>{
    form.append(key,value);
  });

  form.append(
    'favicon_action',
    $('faviconClear').checked ? 'clear' : 'keep'
  );

  const favicon=$('faviconFile').files?.[0];

  if(favicon){
    form.append('favicon',favicon);
  }

  const btn=$('settingsSave');
  btn.disabled=true;

  $('settingsMsg').textContent=
    'Einstellungen werden gespeichert ...';
  $('settingsMsg').className='msg';

  try{
    const response=await fetch(
      '/api/ui-settings',
      {
        method:'POST',
        body:form
      }
    );

    const data=await response.json().catch(()=>({}));

    if(!response.ok){
      throw new Error(
        data.error||`HTTP ${response.status}`
      );
    }

    uiSettings=data.settings||{};
    applyUiSettings(uiSettings);

    setFaviconPreview(
      uiSettings.favicon_url||''
    );

    $('faviconFile').value='';
    $('faviconClear').checked=false;
    $('settingsCode').value='';

    const cert=
      data.certificate_type
      || uiSettings.certificate_type
      || '';

    const url=
      data.url
      || (
        uiSettings.https_enabled
          ? `https://${uiSettings.https_host}/`
          : `http://${uiSettings.https_host}/`
      );

    $('settingsMsg').innerHTML=
      `Gespeichert. ${cert ? `Zertifikat: ${cert}. ` : ''}`
      + `<span class="settingsUrl">${url}</span>`;

    $('settingsMsg').className='msg ok';

    if(
      uiSettings.https_enabled
      && uiSettings.https_redirect
      && location.protocol==='http:'
    ){
      setTimeout(()=>{
        location.href=url;
      },1200);
    }

  }catch(e){
    $('settingsMsg').textContent=e.message;
    $('settingsMsg').className='msg err';
  }finally{
    btn.disabled=false;
  }
}

'''

if "function applyUiSettings(settings)" not in index:
    anchor = "let serviceLinks=[];\n"

    if anchor not in index:
        raise SystemExit(
            "FEHLER: serviceLinks JS-Anker nicht gefunden."
        )

    index = index.replace(
        anchor,
        settings_js + "\n" + anchor,
        1,
    )

# -------------------------------------------------------------------------
# Link-Protokoll-Kompatibilitätsschicht
# -------------------------------------------------------------------------

protocol_compat_js = r'''
/* PVE_LINK_PROTOCOL_COMPAT_V3 */

function dashboardLinkProtocolFromUrl(value){
  const url=String(value||'').trim().toLowerCase();

  if(url.startsWith('https://')){
    return 'https';
  }

  return 'http';
}

function dashboardStripLinkProtocol(value){
  return String(value||'').replace(
    /^https?:\/\//i,
    ''
  );
}

function dashboardSyncLinkProtocol(){
  const protocol=$('linkProtocol');
  const input=$('linkUrl');

  if(!protocol||!input)return;

  const value=String(input.value||'').trim();

  if(/^https:\/\//i.test(value)){
    protocol.value='https';
  }else if(/^http:\/\//i.test(value)){
    protocol.value='http';
  }
}

function dashboardApplyLinkProtocol(){
  const protocol=$('linkProtocol');
  const input=$('linkUrl');

  if(!protocol||!input)return;

  let value=String(input.value||'').trim();

  if(!value)return;

  if(!/^https?:\/\//i.test(value)){
    value=`${protocol.value||'http'}://${value}`;
  }

  input.value=value;
}

if(
  typeof updateMenuEditorForm==='function'
  && !window.__pveProtocolWrappedForm
){
  const originalUpdateMenuEditorForm=
    updateMenuEditorForm;

  updateMenuEditorForm=function(...args){
    const result=
      originalUpdateMenuEditorForm.apply(
        this,
        args
      );

    const wrap=$('menuProtocolWrap');
    const type=$('linkType');

    if(wrap){
      const isLink=
        !type
        || type.value==='link';

      wrap.classList.toggle(
        'menuFormHidden',
        !isLink
      );
    }

    return result;
  };

  window.__pveProtocolWrappedForm=true;
}

if(
  typeof editLink==='function'
  && !window.__pveProtocolWrappedEdit
){
  const originalEditLink=editLink;

  editLink=function(...args){
    const result=
      originalEditLink.apply(
        this,
        args
      );

    const input=$('linkUrl');
    const protocol=$('linkProtocol');

    if(input&&protocol){
      protocol.value=
        dashboardLinkProtocolFromUrl(
          input.value
        );

      input.value=
        dashboardStripLinkProtocol(
          input.value
        );
    }

    return result;
  };

  window.__pveProtocolWrappedEdit=true;
}

if(
  typeof clearLinkForm==='function'
  && !window.__pveProtocolWrappedClear
){
  const originalClearLinkForm=
    clearLinkForm;

  clearLinkForm=function(...args){
    const result=
      originalClearLinkForm.apply(
        this,
        args
      );

    const protocol=$('linkProtocol');

    if(protocol){
      protocol.value='http';
    }

    return result;
  };

  window.__pveProtocolWrappedClear=true;
}

if(
  typeof saveLink==='function'
  && !window.__pveProtocolWrappedSave
){
  const originalSaveLink=saveLink;

  saveLink=async function(...args){
    const type=$('linkType');

    if(!type||type.value==='link'){
      dashboardApplyLinkProtocol();
    }

    return await originalSaveLink.apply(
      this,
      args
    );
  };

  window.__pveProtocolWrappedSave=true;
}

setTimeout(()=>{
  const input=$('linkUrl');

  if(input&&!input.dataset.protocolWatcher){
    input.dataset.protocolWatcher='1';

    input.addEventListener(
      'input',
      dashboardSyncLinkProtocol
    );
  }

  if(
    typeof updateMenuEditorForm==='function'
  ){
    updateMenuEditorForm();
  }
},0);

'''

if "PVE_LINK_PROTOCOL_COMPAT_V3" not in index:
    keydown_anchor = "document.addEventListener('keydown'"

    pos = index.find(keydown_anchor)

    if pos < 0:
        init_match = re.search(
            r'\(async\(\)=>\{',
            index,
        )

        if not init_match:
            raise SystemExit(
                "FEHLER: JavaScript-Einfügepunkt für "
                "HTTP/HTTPS-Auswahl nicht gefunden."
            )

        pos = init_match.start()

    index = (
        index[:pos]
        + protocol_compat_js
        + "\n"
        + index[pos:]
    )

if "await loadUiSettings();" not in index:
    needle = "(async()=>{\n  try{await info()}catch(e){}\n"

    replacement = (
        "(async()=>{\n"
        "  await loadUiSettings();\n"
        "  try{await info()}catch(e){}\n"
    )

    if needle not in index:
        raise SystemExit(
            "FEHLER: Initialisierungs-Anker nicht gefunden."
        )

    index = index.replace(
        needle,
        replacement,
        1,
    )

compile(app,str(app_path),"exec")

app_tmp = app_path.with_suffix(".py.settings")
index_tmp = index_path.with_suffix(".html.settings")

app_tmp.write_text(app,encoding="utf-8")
index_tmp.write_text(index,encoding="utf-8")

app_tmp.replace(app_path)
index_tmp.replace(index_path)

print("[OK] Flask Settings-API eingebaut.")
print("[OK] Dashboard-Einstellungsdialog eingebaut.")
print("[OK] Menü-Link-Protokoll HTTP/HTTPS eingebaut.")
PY

# V133: Bestehende V131/V132-Dashboards explizit migrieren.
python3 - "$APP" "$INDEX" "$SETTINGS_FILE" <<'PYV133'
from pathlib import Path
import json
import re
import sys

app_path = Path(sys.argv[1])
index_path = Path(sys.argv[2])
settings_path = Path(sys.argv[3])

app = app_path.read_text(encoding="utf-8")
index = index_path.read_text(encoding="utf-8")

THEME_DEFAULTS = {
    "theme_bg": "#08101b",
    "theme_panel": "#101a29",
    "theme_panel2": "#131f31",
    "theme_line": "#28364b",
    "theme_text": "#eef5ff",
    "theme_muted": "#92a4bc",
    "theme_accent": "#64a7ff",
    "theme_accent2": "#9b7cff",
    "theme_good": "#37d996",
    "theme_warn": "#ffbd4a",
    "theme_bad": "#ff5f6d",
}

COLOR_RE = re.compile(r"^#[0-9A-Fa-f]{6}$")


def theme_lines(indent):
    return "".join(
        f'{indent}"{key}": "{value}",\n'
        for key, value in THEME_DEFAULTS.items()
    )


try:
    settings = json.loads(
        settings_path.read_text(encoding="utf-8")
    )
    if not isinstance(settings, dict):
        settings = {}
except Exception:
    settings = {}

settings_changed = False

for key, default in THEME_DEFAULTS.items():
    value = str(settings.get(key, "")).strip()
    if not COLOR_RE.fullmatch(value):
        settings[key] = default
        settings_changed = True

if settings_changed or not settings_path.exists():
    settings_path.parent.mkdir(parents=True, exist_ok=True)
    settings_path.write_text(
        json.dumps(
            settings,
            ensure_ascii=False,
            indent=2,
        ) + "\n",
        encoding="utf-8",
    )


m = re.search(
    r'(def read_ui_settings\(\):\s*\n'
    r'\s*defaults\s*=\s*\{\s*\n)'
    r'(.*?)'
    r'(\n\s*\}\s*\n)',
    app,
    re.S,
)

if not m:
    raise SystemExit(
        "FEHLER: read_ui_settings()-Defaults nicht gefunden."
    )

if '"theme_bg"' not in m.group(2):
    body = m.group(2)
    if body and not body.endswith("\n"):
        body += "\n"
    body += theme_lines("        ")
    app = (
        app[:m.start()]
        + m.group(1)
        + body
        + m.group(3)
        + app[m.end():]
    )

m = re.search(
    r'(helper_payload\s*=\s*\{\s*\n)'
    r'(.*?)'
    r'(\n\s*\}\s*\n\s*\n'
    r'\s*favicon\s*=\s*request\.files\.get\("favicon"\))',
    app,
    re.S,
)

if not m:
    raise SystemExit(
        "FEHLER: helper_payload der Settings-API nicht gefunden."
    )

if '"theme_bg"' not in m.group(2):
    theme_payload = "".join(
        f'        "{key}": str(payload.get("{key}", "")).strip(),\n'
        for key in THEME_DEFAULTS
    )
    body = m.group(2)
    if body and not body.endswith("\n"):
        body += "\n"
    body += theme_payload
    app = (
        app[:m.start()]
        + m.group(1)
        + body
        + m.group(3)
        + app[m.end():]
    )


theme_html = r'''
      <div class="full">
        <div class="themeSectionHead">
          <div>
            <strong>Farbschema</strong>
            <span>Farben werden sofort als Vorschau angezeigt.</span>
          </div>
          <button
            type="button"
            class="themeReset"
            onclick="resetThemeColors()"
          >Standardfarben</button>
        </div>

        <div class="themeGrid">
          <div class="themeColor"><label for="themeBg">Hintergrund</label><input id="themeBg" type="color" value="#08101b" oninput="previewThemeColors()"></div>
          <div class="themeColor"><label for="themePanel">Panel dunkel</label><input id="themePanel" type="color" value="#101a29" oninput="previewThemeColors()"></div>
          <div class="themeColor"><label for="themePanel2">Panel hell</label><input id="themePanel2" type="color" value="#131f31" oninput="previewThemeColors()"></div>
          <div class="themeColor"><label for="themeLine">Linien / Rahmen</label><input id="themeLine" type="color" value="#28364b" oninput="previewThemeColors()"></div>
          <div class="themeColor"><label for="themeText">Text</label><input id="themeText" type="color" value="#eef5ff" oninput="previewThemeColors()"></div>
          <div class="themeColor"><label for="themeMuted">Sekundärtext</label><input id="themeMuted" type="color" value="#92a4bc" oninput="previewThemeColors()"></div>
          <div class="themeColor"><label for="themeAccent">Akzent</label><input id="themeAccent" type="color" value="#64a7ff" oninput="previewThemeColors()"></div>
          <div class="themeColor"><label for="themeAccent2">Akzent 2</label><input id="themeAccent2" type="color" value="#9b7cff" oninput="previewThemeColors()"></div>
          <div class="themeColor"><label for="themeGood">OK</label><input id="themeGood" type="color" value="#37d996" oninput="previewThemeColors()"></div>
          <div class="themeColor"><label for="themeWarn">Warnung</label><input id="themeWarn" type="color" value="#ffbd4a" oninput="previewThemeColors()"></div>
          <div class="themeColor"><label for="themeBad">Fehler</label><input id="themeBad" type="color" value="#ff5f6d" oninput="previewThemeColors()"></div>
        </div>

        <div class="themeHint">
          Erst „Einstellungen speichern“ übernimmt das Farbschema dauerhaft.
        </div>
      </div>

'''

if 'id="themeBg"' not in index:
    anchor = (
        '      <div class="full">\n'
        '        <label for="faviconFile">Favicon hochladen</label>'
    )

    if anchor not in index:
        raise SystemExit(
            "FEHLER: Favicon-Feld als Theme-Einfügepunkt nicht gefunden."
        )

    index = index.replace(
        anchor,
        theme_html + anchor,
        1,
    )


theme_js = r'''
const THEME_DEFAULTS={
  theme_bg:'#08101b',
  theme_panel:'#101a29',
  theme_panel2:'#131f31',
  theme_line:'#28364b',
  theme_text:'#eef5ff',
  theme_muted:'#92a4bc',
  theme_accent:'#64a7ff',
  theme_accent2:'#9b7cff',
  theme_good:'#37d996',
  theme_warn:'#ffbd4a',
  theme_bad:'#ff5f6d'
};

const THEME_VARS={
  theme_bg:'--bg',
  theme_panel:'--panel',
  theme_panel2:'--panel2',
  theme_line:'--line',
  theme_text:'--text',
  theme_muted:'--muted',
  theme_accent:'--accent',
  theme_accent2:'--accent2',
  theme_good:'--good',
  theme_warn:'--warn',
  theme_bad:'--bad'
};

const THEME_FIELDS={
  theme_bg:'themeBg',
  theme_panel:'themePanel',
  theme_panel2:'themePanel2',
  theme_line:'themeLine',
  theme_text:'themeText',
  theme_muted:'themeMuted',
  theme_accent:'themeAccent',
  theme_accent2:'themeAccent2',
  theme_good:'themeGood',
  theme_warn:'themeWarn',
  theme_bad:'themeBad'
};

function validThemeColor(value,fallback){
  const color=String(value||'').trim();
  return /^#[0-9a-f]{6}$/i.test(color)
    ? color.toLowerCase()
    : fallback;
}

function applyThemeColors(settings){
  const root=document.documentElement;
  Object.entries(THEME_VARS).forEach(([key,cssVar])=>{
    root.style.setProperty(
      cssVar,
      validThemeColor(
        settings?.[key],
        THEME_DEFAULTS[key]
      )
    );
  });
}

function fillThemeInputs(settings){
  Object.entries(THEME_FIELDS).forEach(([key,id])=>{
    const el=$(id);
    if(el){
      el.value=validThemeColor(
        settings?.[key],
        THEME_DEFAULTS[key]
      );
    }
  });
}

function themeFromInputs(){
  const theme={};
  Object.entries(THEME_FIELDS).forEach(([key,id])=>{
    theme[key]=validThemeColor(
      $(id)?.value,
      THEME_DEFAULTS[key]
    );
  });
  return theme;
}

function previewThemeColors(){
  applyThemeColors(themeFromInputs());
}

function resetThemeColors(){
  fillThemeInputs(THEME_DEFAULTS);
  previewThemeColors();
}

'''

if "const THEME_DEFAULTS={" not in index:
    anchor = "function ensureFaviconLink(){"
    if anchor not in index:
        raise SystemExit(
            "FEHLER: ensureFaviconLink() für Theme-JS nicht gefunden."
        )
    index = index.replace(
        anchor,
        theme_js + anchor,
        1,
    )

apply_match = re.search(
    r'function applyUiSettings\(settings\)\{.*?\n\}',
    index,
    re.S,
)
if not apply_match:
    raise SystemExit("FEHLER: applyUiSettings() nicht gefunden.")

apply_block = apply_match.group(0)
if "applyThemeColors(uiSettings);" not in apply_block:
    needle = "  const favicon=ensureFaviconLink();"
    if needle not in apply_block:
        raise SystemExit(
            "FEHLER: Favicon-Anker in applyUiSettings() fehlt."
        )
    apply_block = apply_block.replace(
        needle,
        "  applyThemeColors(uiSettings);\n\n" + needle,
        1,
    )
    index = (
        index[:apply_match.start()]
        + apply_block
        + index[apply_match.end():]
    )

open_match = re.search(
    r'async function openDashboardSettings\(\)\{.*?\n\}',
    index,
    re.S,
)
if not open_match:
    raise SystemExit(
        "FEHLER: openDashboardSettings() nicht gefunden."
    )

open_block = open_match.group(0)
if "fillThemeInputs(settings);" not in open_block:
    needle = "  $('faviconFile').value='';"
    if needle not in open_block:
        raise SystemExit(
            "FEHLER: Favicon-Anker in openDashboardSettings() fehlt."
        )
    open_block = open_block.replace(
        needle,
        "  fillThemeInputs(settings);\n\n" + needle,
        1,
    )
    index = (
        index[:open_match.start()]
        + open_block
        + index[open_match.end():]
    )

save_match = re.search(
    r'async function saveDashboardSettings\(\)\{.*?\n\}',
    index,
    re.S,
)
if not save_match:
    raise SystemExit(
        "FEHLER: saveDashboardSettings() nicht gefunden."
    )

save_block = save_match.group(0)
if "const theme=themeFromInputs();" not in save_block:
    needle = "  form.append('code',code);"
    if needle not in save_block:
        raise SystemExit(
            "FEHLER: Code-Anker in saveDashboardSettings() fehlt."
        )
    addition = """  form.append('code',code);

  const theme=themeFromInputs();

  Object.entries(theme).forEach(([key,value])=>{
    form.append(key,value);
  });"""
    save_block = save_block.replace(
        needle,
        addition,
        1,
    )
    index = (
        index[:save_match.start()]
        + save_block
        + index[save_match.end():]
    )

for required in (
    'id="themeBg"',
    "const THEME_DEFAULTS={",
    "applyThemeColors(uiSettings);",
    "fillThemeInputs(settings);",
    "const theme=themeFromInputs();",
):
    if required not in index:
        raise SystemExit(
            "FEHLER: Theme-Migration unvollständig: " + required
        )

for required in (
    '"theme_bg"',
    '"theme_bad"',
):
    if required not in app:
        raise SystemExit(
            "FEHLER: Settings-API Theme-Migration unvollständig: "
            + required
        )

app_path.write_text(app, encoding="utf-8")
index_path.write_text(index, encoding="utf-8")

print("[OK] Bestehende Dashboard-Settings auf Theme V133 migriert.")
PYV133

chmod 644 "$APP" "$INDEX"
chown root:root "$APP" "$INDEX"

python3 -m py_compile "$APP"
python3 -m py_compile "$SETTINGS_HELPER"

systemctl restart pve-sensor-web.service
systemctl restart nginx

sleep 2

echo
echo "API-Test:"
curl -fsS http://127.0.0.1:9105/api/ui-settings |
    python3 -m json.tool || true

echo
echo "============================================================"
echo " FERTIG"
echo "============================================================"
echo
echo "Im Dashboard:"
echo "  ☰ Menü"
echo "  -> ⚙ Dienste verwalten"
echo "     -> Links mit HTTP / HTTPS Auswahl"
echo "  -> 🎨 Dashboard anpassen"
echo "     -> Webseitenname"
echo "     -> Menüname"
echo "     -> Favicon"
echo "     -> HTTPS"
echo
echo "HTTPS:"
echo "  Vorhandenes Let's-Encrypt-Zertifikat wird automatisch genutzt."
echo "  Sonst wird ein selbstsigniertes Zertifikat erzeugt."
echo
echo "Browser anschließend einmal:"
echo "  STRG + F5"
echo
echo "Backup:"
echo "  $BACKUP"
echo
echo "Log:"
echo "  $LOGFILE"
echo "============================================================"
