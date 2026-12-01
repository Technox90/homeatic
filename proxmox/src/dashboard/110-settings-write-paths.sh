# =============================================================================
# DASHBOARD SETTINGS - SYSTEMD SCHREIBBEREICHE V2
# =============================================================================

install_dashboard_settings_write_paths() {
    header "DASHBOARD SETTINGS - SCHREIBBEREICHE V2"

    local service="pve-sensor-web.service"
    local dropin_dir="/etc/systemd/system/${service}.d"
    local dropin="${dropin_dir}/dashboard-settings-write.conf"

    mkdir -p \
        "$dropin_dir" \
        /var/lib/pve-sensor-dashboard-web \
        /opt/dashboard/static \
        /etc/pve-sensor-dashboard \
        /etc/nginx/sites-available \
        /etc/nginx/sites-enabled

    chown pve-monitor:pve-monitor /var/lib/pve-sensor-dashboard-web
    chmod 700 /var/lib/pve-sensor-dashboard-web

    cat > "$dropin" <<'EOF'
[Service]
# Basis-Sandbox weiter aktiv.
# /etc/pve-sensor-dashboard wird bewusst NICHT read-only gesetzt, weil dort
# UI-Einstellungen und lokale TLS-Dateien gespeichert werden.

ReadOnlyPaths=
ReadOnlyPaths=/opt/dashboard /var/lib/pve-sensor-dashboard

ReadWritePaths=
ReadWritePaths=/var/lib/pve-sensor-dashboard-web
ReadWritePaths=/opt/dashboard/static
ReadWritePaths=/etc/pve-sensor-dashboard
ReadWritePaths=/etc/nginx/sites-available
ReadWritePaths=/etc/nginx/sites-enabled
EOF

    chmod 644 "$dropin"
    chown root:root "$dropin"

    systemd-analyze verify \
        "/etc/systemd/system/${service}" \
        >/dev/null

    systemctl daemon-reload
    systemctl restart "$service"

    sleep 1

    systemctl is-active --quiet "$service" || \
        die "Dashboard-Webdienst läuft nach Schreibrechte-Fix nicht."

    local pid
    pid="$(
        systemctl show "$service" \
            -p MainPID \
            --value
    )"

    [[ "$pid" =~ ^[0-9]+$ ]] && (( pid > 1 )) || \
        die "Dashboard-Webdienst MainPID fehlt."

    local dir testfile

    for dir in \
        /var/lib/pve-sensor-dashboard-web \
        /opt/dashboard/static \
        /etc/pve-sensor-dashboard \
        /etc/nginx/sites-available \
        /etc/nginx/sites-enabled
    do
        testfile="${dir}/.pve-dashboard-write-test-$$"

        if ! nsenter -t "$pid" -m -- \
            sh -c 'touch "$1" && rm -f "$1"' sh "$testfile" 2>/dev/null
        then
            die "Dashboard-Customizing-Pfad weiterhin nicht schreibbar: $dir"
        fi
    done

    ok "Dashboard-Customizing-Schreibbereiche korrekt freigegeben."
}


