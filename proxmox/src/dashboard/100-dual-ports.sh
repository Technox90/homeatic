# =============================================================================
# V68 · DASHBOARD HTTP 80 + HTTPS 443 · CA-OUTPUT-FIX FEST INTEGRIERT
# =============================================================================

configure_dashboard_dual_ports_v65() {
    (( INSTALL_DASHBOARD )) || return 0

    local ip="${DASHBOARD_IP:-}"
    local hostname=""
    local cert_dir=""
    local issued=""
    local cert=""
    local key=""
    local helper="/usr/local/sbin/pve-dashboard-settings-helper"

    ip="${ip:-$(hostname -I | awk '{print $1}')}"
    hostname="$(hostname -s)"

    [[ -n "$ip" ]] || die "Dashboard-IP für TLS fehlt."
    [[ -x "$helper" ]] || die "Dashboard Settings Helper fehlt."

    cert_dir="$(mktemp -d /tmp/pve-dashboard-v67.XXXXXX)"

    read_issued_cert_pair_v68 \
        "$ip" \
        "$hostname" \
        "$cert_dir" \
        cert \
        key

    [[ -s "$cert" ]] || \
        die "Dashboard: erzeugtes Zertifikat wurde nicht gefunden."

    [[ -s "$key" ]] || \
        die "Dashboard: erzeugter Zertifikatsschlüssel wurde nicht gefunden."

    mkdir -p /etc/pve-sensor-dashboard
    cp -f "$cert" /etc/pve-sensor-dashboard/dashboard.crt
    cp -f "$key" /etc/pve-sensor-dashboard/dashboard.key
    chmod 644 /etc/pve-sensor-dashboard/dashboard.crt
    chmod 600 /etc/pve-sensor-dashboard/dashboard.key
    printf '%s\n' "$ip" > /etc/pve-sensor-dashboard/tls-host.txt
    chmod 600 /etc/pve-sensor-dashboard/tls-host.txt

    rm -rf "$cert_dir"

    python3 - "$ip" <<'PY' | "$helper" apply
import json
import sys
from pathlib import Path

ip = sys.argv[1]
settings_file = Path("/etc/pve-sensor-dashboard/ui.json")

try:
    current = json.loads(settings_file.read_text(encoding="utf-8"))
except Exception:
    current = {}

print(json.dumps({
    "website_name": current.get("website_name") or "PVE Hardware Monitor",
    "menu_name": current.get("menu_name") or "Server-Menü",
    "https_enabled": True,
    "https_redirect": True,
    "https_host": ip,
    "favicon_action": "keep",
}))
PY

    nginx -t
    systemctl reload nginx

    curl -fsS http://127.0.0.1/ >/dev/null
    curl -kfsS https://127.0.0.1/ >/dev/null

    register_managed_tls_service_v88 "host-dashboard" "0" "PVE Dashboard" "$ip" "$hostname"
    ok "Dashboard HTTPS: https://${ip}/ · HTTP leitet automatisch um."
}

