# =============================================================================
# DASHBOARD
# =============================================================================

# =============================================================================
# V152 · DASHBOARD UPDATE-MODUS
# =============================================================================
#
# Ein bereits vollständig aktuelles Dashboard wird bei einem normalen Update
# NICHT mehr auf die alte V139-Basis zurückgesetzt und anschließend durch alle
# historischen Migrationen V42..V81 wieder hochgepatcht.
#
# Nur alte/unvollständige Installationen sowie bewusste Neuaufbauten benutzen
# den Legacy-Bootstrap. Aktuelle Installationen werden in-place aktualisiert.
# =============================================================================

DASHBOARD_FAST_UPDATE_V152="${DASHBOARD_FAST_UPDATE_V152:-0}"

dashboard_has_current_state_v152() {
    local index="/opt/dashboard/static/index.html"
    local app="/opt/dashboard/app.py"
    local collector="/opt/dashboard/collector.py"
    local marker=""

    [[ -f "$index" && -f "$app" && -f "$collector" ]] || return 1

    local index_markers=(
        'id="dashboardSettingsHubButton"'
        'id="dashboardGithubLink"'
        'PVE_SETTINGS_MENU_VISIBILITY_V133'
        'PVE_CATEGORY_UI_TEST_V1'
        'PVE_CATEGORY_ASSIGNMENT_FIX_V2'
        'PVE_UPS_UI_FIX_V3'
        'SETTINGS_REMEMBER_KEY'
        'PVE_DASHBOARD_LAYOUT_UI_V71'
        'PVE_PIHOLE_SETTINGS_UI_V78'
        'PVE_PIHOLE_MENU_ISOLATION_V80'
        'PVE_SETTINGS_PANELS_HOST_V81'
    )

    for marker in "${index_markers[@]}"; do
        grep -Fq "$marker" "$index" || return 1
    done

    grep -Eq 'PVE_DASHBOARD_BRANDING_V(151|153|154)' "$index" || return 1

    grep -Fq '"theme_bg"' "$app" || return 1
    grep -Fq 'PVE_UPS_SETTINGS_V2' "$app" || return 1
    grep -Fq 'PVE_DASHBOARD_LAYOUT_API_V71' "$app" || return 1
    grep -Fq 'PVE_PIHOLE_SETTINGS_API_V78' "$app" || return 1
    grep -Fq 'PVE_PIHOLE_COLLECTOR_SETTINGS_V78' "$collector" || return 1

    return 0
}

prepare_dashboard_update_mode_v152() {
    DASHBOARD_FAST_UPDATE_V152=0

    if (( ${RESET_DASHBOARD_DATA:-0} || ${RESET_DASHBOARD_APP_ONLY:-0} )); then
        info "Dashboard V152: Neuaufbau gewählt · vollständiger Bootstrap erforderlich."
        return 0
    fi

    if dashboard_has_current_state_v152; then
        DASHBOARD_FAST_UPDATE_V152=1
        ok "Dashboard V152: aktueller Stand erkannt · schnelles In-place-Update."
        info "Historische Dashboard-Migrationen werden übersprungen."
        info "Bestehende App-, Frontend-, Logo- und Favicon-Dateien bleiben erhalten."
    else
        info "Dashboard V152: älterer/unvollständiger Stand erkannt."
        info "Einmaliger Kompatibilitäts-Bootstrap wird ausgeführt."
    fi
}

# V139: Die großen Dashboard-Quellen liegen als echte Dateien im Repository.
# Der Ref zeigt auf den unveränderlichen Commit, in dem die V139-Basisdateien
# abgelegt wurden. Dadurch kann ein späteres main-Update keinen alten Installer
# mit inkompatiblen Dashboard-Dateien mischen.
PROXMOX_DASHBOARD_ASSET_REF="4d884960334c38c8e4f7ba13728fc6e1b67d7a1d"
PROXMOX_DASHBOARD_RAW_BASE="https://raw.githubusercontent.com/Technox90/homeatic/${PROXMOX_DASHBOARD_ASSET_REF}/dashboard"

download_dashboard_asset_v139() {
    local name="$1"
    local target="$2"
    local url="${PROXMOX_DASHBOARD_RAW_BASE}/${name}"
    local tmp="${target}.tmp"

    if [[ -s "$target" ]]; then
        return 0
    fi

    mkdir -p "$(dirname "$target")"
    rm -f "$tmp"

    curl --fail --silent --show-error --location \
        --retry 3 --retry-delay 2 --connect-timeout 15 \
        "$url" -o "$tmp" ||
        die "Dashboard-Datei konnte nicht geladen werden: $url"

    [[ -s "$tmp" ]] || die "Dashboard-Datei ist leer: $url"
    mv -f "$tmp" "$target"
}

install_proxmox_dashboard_sources_v139() {
    local app_dir="$1"
    local static_dir="$2"
    local cache_dir="${PROXMOX_DOWNLOAD_DIR}/dashboard/${PROXMOX_DASHBOARD_ASSET_REF}"

    mkdir -p "$cache_dir" "$app_dir" "$static_dir"
    chmod 700 "$PROXMOX_DOWNLOAD_DIR"
    chmod 755 "$cache_dir"

    download_dashboard_asset_v139 "collector.py" "$cache_dir/collector.py"
    download_dashboard_asset_v139 "app.py" "$cache_dir/app.py"
    download_dashboard_asset_v139 "index.html" "$cache_dir/index.html"

    install -m 0644 -o root -g root "$cache_dir/collector.py" "$app_dir/collector.py"
    install -m 0644 -o root -g root "$cache_dir/app.py" "$app_dir/app.py"
    install -m 0644 -o root -g root "$cache_dir/index.html" "$static_dir/index.html"

    ok "Dashboard-Quellen aus GitHub/Download-Cache installiert."
    info "Cache: $cache_dir"
}

install_dashboard() {
    header "SERVER-DASHBOARD INSTALLIEREN / AKTUALISIEREN"

    local APP_DIR="/opt/dashboard"
    local DATA_DIR="/var/lib/pve-sensor-dashboard"
    local STATIC_DIR="${APP_DIR}/static"
    local CONTROL_DIR="/etc/pve-sensor-dashboard"
    local CONTROL_HASH="${CONTROL_DIR}/control.hash"
    local WEB_DATA_DIR="/var/lib/pve-sensor-dashboard-web"
    local APP_PORT="9105"
    local POWER_HELPER="/usr/local/sbin/pve-sensor-powerctl"
    local SUDOERS_FILE="/etc/sudoers.d/pve-sensor-dashboard"

    apt-get update
    apt-get install -y \
        nginx \
        python3 \
        python3-flask \
        python3-psutil \
        gunicorn \
        lm-sensors \
        smartmontools \
        nvme-cli \
        pciutils \
        util-linux \
        curl \
        sudo \
        ipmitool

    # Sensor-Treiber nur laden, wenn vom Kernel unterstützt.
    for module in coretemp intel_rapl_common intel_rapl_msr drivetemp nct6775; do
        if modinfo "$module" >/dev/null 2>&1; then
            modprobe "$module" 2>/dev/null || true
        fi
    done

    cat > /etc/modules-load.d/pve-sensor-dashboard.conf <<'EOF'
coretemp
intel_rapl_common
intel_rapl_msr
drivetemp
EOF

    # Bestehendes Dashboard IMMER zuerst sichern, bevor Update/Reset beginnt.
    if [[ -d "$APP_DIR" || -d "$DATA_DIR" ||
          -f "$CONTROL_HASH" ||
          -d /var/lib/pve-sensor-dashboard-web ]]; then

        local backup="/home/backups/pve-sensor-dashboard-backup-$(date +%Y%m%d-%H%M%S)"
        mkdir -p "$backup"

        [[ -d "$APP_DIR" ]] && cp -a "$APP_DIR" "$backup/app" 2>/dev/null || true
        [[ -d "$DATA_DIR" ]] && cp -a "$DATA_DIR" "$backup/data" 2>/dev/null || true
        [[ -f "$CONTROL_HASH" ]] && cp -a "$CONTROL_HASH" "$backup/control.hash" 2>/dev/null || true
        [[ -d /var/lib/pve-sensor-dashboard-web ]] && \
            cp -a /var/lib/pve-sensor-dashboard-web "$backup/web-data" 2>/dev/null || true
        [[ -f /etc/systemd/system/pve-sensor-web.service ]] && \
            cp -a /etc/systemd/system/pve-sensor-web.service "$backup/" 2>/dev/null || true
        [[ -f /etc/systemd/system/pve-sensor-collector.service ]] && \
            cp -a /etc/systemd/system/pve-sensor-collector.service "$backup/" 2>/dev/null || true
        [[ -f /etc/systemd/system/pve-sensor-collector.timer ]] && \
            cp -a /etc/systemd/system/pve-sensor-collector.timer "$backup/" 2>/dev/null || true

        ok "Dashboard-Backup erstellt: $backup"
    fi

    if (( RESET_DASHBOARD_DATA )); then
        echo "Dashboard komplett zurücksetzen ..."
        systemctl stop pve-sensor-collector.timer 2>/dev/null || true
        systemctl stop pve-sensor-web.service 2>/dev/null || true

        rm -rf "$APP_DIR"
        rm -rf "$DATA_DIR"
        rm -rf /var/lib/pve-sensor-dashboard-web
        rm -f "$CONTROL_HASH"

    elif (( RESET_DASHBOARD_APP_ONLY )); then
        echo "Dashboard-Programmdateien neu aufbauen ..."
        systemctl stop pve-sensor-collector.timer 2>/dev/null || true
        systemctl stop pve-sensor-web.service 2>/dev/null || true

        # Messdaten, Links und Steuer-Code bleiben bewusst bestehen.
        rm -rf "$APP_DIR"
    fi

    # V124: WEB_DATA_DIR muss bereits VOR dem Start von pve-sensor-web
    # existieren. Ein vorhandenes systemd-Drop-in verwendet diesen Pfad als
    # ReadWritePaths; fehlt er, bricht systemd mit status=226/NAMESPACE ab.
    mkdir -p "$APP_DIR" "$DATA_DIR" "$STATIC_DIR" "$CONTROL_DIR" "$WEB_DATA_DIR"

    if ! id -u pve-monitor >/dev/null 2>&1; then
        useradd --system --home-dir "$APP_DIR" --shell /usr/sbin/nologin pve-monitor
    fi

    chown root:pve-monitor "$DATA_DIR" "$CONTROL_DIR"
    chmod 750 "$DATA_DIR" "$CONTROL_DIR"

    chown pve-monitor:pve-monitor "$WEB_DATA_DIR"
    chmod 700 "$WEB_DATA_DIR"

    # -------------------------------------------------------------------------
    # Collector
    # -------------------------------------------------------------------------

    if (( DASHBOARD_FAST_UPDATE_V152 )); then
        ok "Dashboard-Programmstand bleibt erhalten · kein Rücksetzen auf V139-Basis."
        info "Aktualisiert werden nur aktuelle V152-Komponenten und Konfigurationen."
    else
        install_proxmox_dashboard_sources_v139 "$APP_DIR" "$STATIC_DIR"
    fi

    # -------------------------------------------------------------------------
    # Flask App
    # -------------------------------------------------------------------------

    # V139: app.py wurde zusammen mit collector.py aus dem Repository installiert.

    # -------------------------------------------------------------------------
    # Frontend
    # -------------------------------------------------------------------------

    # V139: index.html wurde zusammen mit den Python-Quellen installiert.

    # -------------------------------------------------------------------------
    # Steuer-Code / Power Helper
    # -------------------------------------------------------------------------

    if [[ -n "$CONTROL_CODE" || ! -f "$CONTROL_HASH" ]]; then
        [[ -n "$CONTROL_CODE" ]] || die "Kein Steuer-Code vorhanden."

        CONTROL_CODE_ENV="$CONTROL_CODE" python3 <<'PYHASH' > "$CONTROL_HASH"
import os
from werkzeug.security import generate_password_hash
print(generate_password_hash(os.environ["CONTROL_CODE_ENV"], method="scrypt"))
PYHASH

        chown root:pve-monitor "$CONTROL_HASH"
        chmod 640 "$CONTROL_HASH"
        CONTROL_CODE=""
    else
        chown root:pve-monitor "$CONTROL_HASH"
        chmod 640 "$CONTROL_HASH"
    fi

    cat > "$POWER_HELPER" <<'POWERHELPER'
#!/usr/bin/env bash
set -Eeuo pipefail

case "${1:-}" in
    reboot)
        exec /usr/bin/systemd-run \
            --quiet \
            --unit="pve-dashboard-reboot-$(date +%s)" \
            --on-active=3s \
            /usr/bin/systemctl reboot
        ;;
    poweroff)
        exec /usr/bin/systemd-run \
            --quiet \
            --unit="pve-dashboard-poweroff-$(date +%s)" \
            --on-active=3s \
            /usr/bin/systemctl poweroff
        ;;
    *)
        echo "Ungültige Aktion." >&2
        exit 2
        ;;
esac
POWERHELPER

    chown root:root "$POWER_HELPER"
    chmod 755 "$POWER_HELPER"

    cat > "$SUDOERS_FILE" <<EOF
pve-monitor ALL=(root) NOPASSWD: ${POWER_HELPER} reboot, ${POWER_HELPER} poweroff
EOF
    chmod 440 "$SUDOERS_FILE"
    visudo -cf "$SUDOERS_FILE" >/dev/null || die "sudoers-Konfiguration ungültig."

    # Komfortbefehl: Code ohne alten Code neu setzen (nur root).
    cat > /usr/local/sbin/pve-dashboard-set-code <<'RESETPASS'
#!/usr/bin/env bash
set -Eeuo pipefail

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "Als root ausführen."
    exit 1
}

HASH="/etc/pve-sensor-dashboard/control.hash"

while true; do
    read -rsp "Neuen Steuer-Code (mindestens 6 Zeichen): " A
    echo
    [[ ${#A} -ge 6 ]] || {
        echo "Mindestens 6 Zeichen."
        continue
    }

    read -rsp "Neuen Steuer-Code wiederholen: " B
    echo

    [[ "$A" == "$B" ]] || {
        echo "Eingaben stimmen nicht überein."
        continue
    }

    break
done

[[ -f "$HASH" ]] && cp -a "$HASH" "${HASH}.backup-$(date +%Y%m%d-%H%M%S)"

CODE="$A" python3 <<'PY' > "${HASH}.new"
import os
from werkzeug.security import generate_password_hash
print(generate_password_hash(os.environ["CODE"], method="scrypt"))
PY

mv -f "${HASH}.new" "$HASH"
chown root:pve-monitor "$HASH"
chmod 640 "$HASH"

unset A B
echo "Steuer-Code erfolgreich geändert."
RESETPASS

    chmod 700 /usr/local/sbin/pve-dashboard-set-code

    # -------------------------------------------------------------------------
    # systemd
    # -------------------------------------------------------------------------

    cat > /etc/systemd/system/pve-sensor-collector.service <<EOF
[Unit]
Description=PVE Hardware Sensor Collector
After=local-fs.target

[Service]
Type=oneshot
ExecStart=/usr/bin/python3 ${APP_DIR}/collector.py
Environment=PVE_MONITOR_RETENTION_DAYS=35
EOF

    cat > /etc/systemd/system/pve-sensor-collector.timer <<'EOF'
[Unit]
Description=PVE Hardware Sensor Collector Timer

[Timer]
OnBootSec=10s
OnUnitActiveSec=15s
AccuracySec=1s
Persistent=true

[Install]
WantedBy=timers.target
EOF

    cat > /etc/systemd/system/pve-sensor-web.service <<EOF
[Unit]
Description=PVE Hardware Monitor Web API
After=network-online.target
Wants=network-online.target

[Service]
User=pve-monitor
Group=pve-monitor
WorkingDirectory=${APP_DIR}
ExecStart=/usr/bin/gunicorn --workers 1 --threads 4 --bind 127.0.0.1:${APP_PORT} --access-logfile - --error-logfile - app:app
Restart=always
RestartSec=2
PrivateTmp=true
ProtectSystem=full
ProtectHome=true
ReadOnlyPaths=${APP_DIR} ${DATA_DIR} ${CONTROL_DIR}

[Install]
WantedBy=multi-user.target
EOF

    # -------------------------------------------------------------------------
    # Nginx
    # -------------------------------------------------------------------------

    if ss -ltnp 2>/dev/null | grep -Eq ":${DASHBOARD_PORT}[[:space:]]" &&
       ! ss -ltnp 2>/dev/null | grep -E ":${DASHBOARD_PORT}[[:space:]].*nginx" >/dev/null; then
        die "Port ${DASHBOARD_PORT} ist bereits von einem anderen Dienst belegt."
    fi

    rm -f /etc/nginx/sites-enabled/default

    cat > /etc/nginx/sites-available/pve-sensor-dashboard <<EOF
server {
    listen ${DASHBOARD_PORT};
    server_name ${DASHBOARD_IP} _;

    access_log /var/log/nginx/pve-sensor-dashboard.access.log;
    error_log  /var/log/nginx/pve-sensor-dashboard.error.log;

    location / {
        proxy_pass http://127.0.0.1:${APP_PORT};
        proxy_http_version 1.1;

        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;

        proxy_connect_timeout 5s;
        proxy_read_timeout 30s;
    }
}
EOF

    ln -sfn \
        /etc/nginx/sites-available/pve-sensor-dashboard \
        /etc/nginx/sites-enabled/pve-sensor-dashboard

    nginx -t

    # -------------------------------------------------------------------------
    # Rechte / Migration / Start
    # -------------------------------------------------------------------------

    chown -R root:root "$APP_DIR"
    chmod 755 "$APP_DIR" "$STATIC_DIR"
    chmod 644 "$APP_DIR/collector.py" "$APP_DIR/app.py" "$STATIC_DIR/index.html"

    # Kompatibilität für ältere Hilfsskripte/Pfade.
    if [[ ! -e /opt/pve-sensor-dashboard ]]; then
        ln -s "$APP_DIR" /opt/pve-sensor-dashboard
    fi

    python3 -m py_compile "$APP_DIR/collector.py" "$APP_DIR/app.py"

    # Vorhandene WAL-Dateien sauber migrieren.
    systemctl stop pve-sensor-collector.timer 2>/dev/null || true
    systemctl stop pve-sensor-web.service 2>/dev/null || true

    if [[ -f "$DATA_DIR/metrics.db" ]]; then
        DB_PATH="$DATA_DIR/metrics.db" python3 <<'PYDB'
import os
import sqlite3
db=os.environ["DB_PATH"]
con=sqlite3.connect(db,timeout=30)
try:
    try:
        con.execute("PRAGMA wal_checkpoint(TRUNCATE)")
    except Exception:
        pass
    con.execute("PRAGMA journal_mode=DELETE")
    con.commit()
finally:
    con.close()
PYDB
        rm -f "$DATA_DIR/metrics.db-wal" "$DATA_DIR/metrics.db-shm"
    fi

    # Erste Messung legt DB an bzw. migriert zusätzliche Spalten.
    /usr/bin/python3 "$APP_DIR/collector.py"

    chown root:pve-monitor "$DATA_DIR"
    chmod 750 "$DATA_DIR"

    [[ -f "$DATA_DIR/metrics.db" ]] && {
        chown root:pve-monitor "$DATA_DIR/metrics.db"
        chmod 640 "$DATA_DIR/metrics.db"
    }

    systemctl daemon-reload
    systemctl enable --now pve-sensor-collector.timer
    systemctl enable --now pve-sensor-web.service
    systemctl enable --now nginx
    systemctl restart nginx

    # V123: Gunicorn kann bei einem frischen Start etwas länger benötigen.
    # /api/info ist DB-unabhängig und eignet sich deshalb als echter
    # Prozess-/HTTP-Readiness-Test. Erst danach werden Messdaten geprüft.
    local dashboard_api_ready=0
    local dashboard_api_try=0

    echo
    echo "Dashboard API-Starttest:"

    for dashboard_api_try in {1..30}; do
        if curl -fsS --max-time 2 \
            "http://127.0.0.1:${APP_PORT}/api/info" \
            >/dev/null 2>&1; then
            dashboard_api_ready=1
            break
        fi

        sleep 1
    done

    if (( dashboard_api_ready == 0 )); then
        warn "Dashboard-Webdienst ist auf Port ${APP_PORT} nicht erreichbar."
        echo
        echo "----- systemctl status pve-sensor-web.service -----"
        systemctl status pve-sensor-web.service --no-pager -l || true
        echo
        echo "----- journalctl pve-sensor-web.service -----"
        journalctl -u pve-sensor-web.service -n 80 --no-pager || true
        echo
        echo "----- Listener Port ${APP_PORT} -----"
        ss -lntp 2>/dev/null | grep -E ":${APP_PORT}([[:space:]]|$)" || true
        die "Dashboard-Webdienst konnte innerhalb von 30 Sekunden nicht gestartet werden."
    fi

    ok "Dashboard-Webdienst antwortet auf 127.0.0.1:${APP_PORT}."

    echo
    echo "Dashboard Messdaten-Test:"
    if curl -fsS --max-time 3 \
        "http://127.0.0.1:${APP_PORT}/api/current" \
        >/dev/null 2>&1; then
        ok "Sensor-API liefert Messwerte."
    else
        warn "Web-API läuft, aber die erste Messung ist noch nicht verfügbar."
    fi

    ok "Dashboard: http://${DASHBOARD_IP}:${DASHBOARD_PORT}/"

    echo
    echo "Intel-RAPL-Erkennung:"
    if [[ -r /sys/class/powercap/intel-rapl:0/energy_uj ]]; then
        echo "  [OK] /sys/class/powercap/intel-rapl:0/energy_uj vorhanden"
        echo "  CPU-Package-Watt wird ab der zweiten Collector-Messung angezeigt."
    else
        echo "  [HINWEIS] Keine Intel-RAPL Package-Zone gefunden."
    fi

    echo
    echo "Steuer-Code später ändern:"
    echo "  pve-dashboard-set-code"
}

