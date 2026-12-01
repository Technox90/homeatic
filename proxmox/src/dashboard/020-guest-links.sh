# -----------------------------------------------------------------------------
# V134 · VORHANDENE INSTALLER-WEB-CTs MIT DASHBOARD-LINKS ABGLEICHEN
# -----------------------------------------------------------------------------
# Ein reines Dashboard-Update setzt die INSTALL_* Flags bestehender Dienste
# nicht. V134 erkennt bekannte vorhandene LXC am Hostnamen und ergänzt nur
# fehlende Dashboard-Links. Vorhandene/manuelle Links bleiben unverändert.

dashboard_existing_ct_ipv4_v134() {
    local ctid="$1"
    local ip=""

    if pct status "$ctid" 2>/dev/null | grep -q 'status: running'; then
        ip="$(
            pct exec "$ctid" -- hostname -I 2>/dev/null |
            tr ' ' '\n' |
            grep -E '^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)' |
            head -n1 || true
        )"
    fi

    if [[ -z "$ip" ]]; then
        ip="$(
            pct config "$ctid" 2>/dev/null |
            sed -n 's/^net[0-9][0-9]*:.*[, ]ip=\([^,]*\).*/\1/p' |
            cut -d/ -f1 |
            grep -E '^(10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.)' |
            head -n1 || true
        )"
    fi

    [[ -n "$ip" ]] || return 1
    printf '%s\n' "$ip"
}

dashboard_reconcile_existing_guests_v134() {
    [[ -f /var/lib/pve-sensor-dashboard-web/links.json ]] || return 0
    command -v pct >/dev/null 2>&1 || return 0

    local ctid=""
    local hostname=""
    local hostkey=""
    local ip=""
    local name=""
    local url=""
    local tmp=""

    tmp="$(mktemp /tmp/pve-dashboard-existing-guests-v134.XXXXXX)"
    : > "$tmp"

    while read -r ctid; do
        [[ "$ctid" =~ ^[0-9]+$ ]] || continue

        hostname="$(
            pct config "$ctid" 2>/dev/null |
            awk -F': ' '/^hostname:/ {print $2; exit}'
        )"

        [[ -n "$hostname" ]] || continue

        hostkey="$(
            printf '%s' "$hostname" |
            tr '[:upper:]_' '[:lower:]-'
        )"

        ip="$(dashboard_existing_ct_ipv4_v134 "$ctid" || true)"
        [[ -n "$ip" ]] || continue

        name=""
        url=""

        case "$hostkey" in
            paperless|paperless-ngx)
                name="Paperless"
                url="https://${ip}/"
                ;;
            pihole|pi-hole)
                name="Pi-hole"
                url="http://${ip}/admin/"
                ;;
            netalertx|netalert)
                name="NetAlertX"
                url="http://${ip}/"
                ;;
            uptime-kuma|uptime)
                name="Uptime Kuma"
                url="https://${ip}/"
                ;;
            vaultwarden)
                name="Vaultwarden"
                url="https://${ip}/"
                ;;
            caddy)
                name="Caddy Reverse Proxy"
                url="http://${ip}/"
                ;;
            stirling-pdf|stirlingpdf|stirling)
                name="Stirling PDF"
                url="https://${ip}/"
                ;;
            ntfy)
                name="ntfy"
                url="https://${ip}/"
                ;;
            forgejo)
                name="Forgejo"
                url="https://${ip}/"
                ;;
            syncthing)
                name="Syncthing"
                url="https://${ip}/"
                ;;
            speedtest-tracker|speedtest)
                name="Speedtest Tracker"
                url="https://${ip}/"
                ;;
            scrutiny)
                name="Scrutiny"
                url="https://${ip}/"
                ;;
            mealie)
                name="Mealie"
                url="https://${ip}/"
                ;;
            proxmox-backup-server|pbs)
                name="Proxmox Backup Server"
                url="https://${ip}:8007/"
                ;;
            pulse)
                name="Pulse"
                url="https://${ip}/"
                ;;
            pve-ups|pveups)
                name="PVE-UPS"
                url="https://${ip}/"
                ;;
            semaphore)
                name="Semaphore"
                url="https://${ip}/"
                ;;
            pocketid|pocket-id)
                name="Pocket ID"
                url="https://${ip}/"
                ;;
            prometheus)
                name="Prometheus"
                url="https://${ip}/"
                ;;
            pve-exporter|prometheus-pve-exporter)
                name="Prometheus PVE Exporter"
                url="https://${ip}/"
                ;;
            grafana)
                name="Grafana"
                url="https://${ip}/"
                ;;
            pangolin)
                name="Pangolin"
                url="http://${ip}:3002/"
                ;;
            gatus)
                name="Gatus"
                url="https://${ip}/"
                ;;
            homepage)
                name="Homepage"
                url="https://${ip}/"
                ;;
            nginx-proxy-manager|nginxproxymanager|npm)
                name="Nginx Proxy Manager"
                url="http://${ip}:81/"
                ;;
            emqx)
                name="EMQX MQTT"
                url="https://${ip}/"
                ;;
            *)
                continue
                ;;
        esac

        printf '%s\t%s\t%s\t%s\n' \
            "$ctid" "$hostname" "$name" "$url" >> "$tmp"

    done < <(pct list 2>/dev/null | awk 'NR>1 {print $1}')

    python3 - \
        /var/lib/pve-sensor-dashboard-web/links.json \
        "$tmp" <<'PYV134LINKS'
#@embed dashboard/payloads/020-guest-links.py
PYV134LINKS

    rm -f "$tmp"

    chown pve-monitor:pve-monitor \
        /var/lib/pve-sensor-dashboard-web/links.json \
        2>/dev/null || true
    chmod 600 \
        /var/lib/pve-sensor-dashboard-web/links.json \
        2>/dev/null || true
}

