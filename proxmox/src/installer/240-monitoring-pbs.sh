# V113 · Monitoring-Stack wirklich miteinander verbinden.
# Prometheus erhält nur Jobs für Komponenten, die in diesem Lauf vorhanden sind.
configure_monitoring_stack_v107() {
    local pve_target="${PVE_EXPORTER_TARGET_IP:-}"
    local prom_cfg=""

    if (( INSTALL_PROMETHEUS && (INSTALL_PVE_EXPORTER || INSTALL_PIHOLE) )); then
        if (( INSTALL_PVE_EXPORTER )); then
            [[ -n "$pve_target" ]] || pve_target="$(
                ip -4 route get "${GATEWAY:-1.1.1.1}" 2>/dev/null |
                awk '{for (i=1;i<=NF;i++) if ($i=="src") {print $(i+1); exit}}'
            )"
            [[ -n "$pve_target" ]] || die "Monitoring: Proxmox-Ziel-IP konnte nicht ermittelt werden."
        fi

        prom_cfg="$(mktemp /tmp/prometheus-proxmox-v113.XXXXXX.yml)"
        cat > "$prom_cfg" <<'EOF'
global:
  scrape_interval: 15s
  evaluation_interval: 15s

scrape_configs:
  - job_name: prometheus
    static_configs:
      - targets: ["127.0.0.1:9090"]
EOF

        if (( INSTALL_PVE_EXPORTER )); then
            cat >> "$prom_cfg" <<EOF

  - job_name: proxmox
    metrics_path: /pve
    params:
      module: [default]
    static_configs:
      - targets: ["${pve_target}"]
    relabel_configs:
      - source_labels: [__address__]
        target_label: __param_target
      - source_labels: [__param_target]
        target_label: instance
      - target_label: __address__
        replacement: "${PVE_EXPORTER_IP}:9221"
EOF
        fi

        if (( INSTALL_PIHOLE )); then
            cat >> "$prom_cfg" <<EOF

  - job_name: pihole
    static_configs:
      - targets: ["${PIHOLE_IP}:9617"]
EOF
        fi

        pct push "$PROMETHEUS_ID" "$prom_cfg" /tmp/prometheus-proxmox-v113.yml >/dev/null
        rm -f "$prom_cfg"

        pct exec "$PROMETHEUS_ID" -- bash -lc '
            set -Eeuo pipefail
            cp -a /etc/prometheus/prometheus.yml "/etc/prometheus/prometheus.yml.v113.bak.$(date +%s)" 2>/dev/null || true
            install -m 0644 /tmp/prometheus-proxmox-v113.yml /etc/prometheus/prometheus.yml
            rm -f /tmp/prometheus-proxmox-v113.yml
            if command -v promtool >/dev/null 2>&1; then
                promtool check config /etc/prometheus/prometheus.yml
            fi
            systemctl restart prometheus
            systemctl is-active --quiet prometheus
        '

        if (( INSTALL_PVE_EXPORTER )); then
            local prom_pve_ok=0
            for _ in $(seq 1 45); do
                if curl -fsS --max-time 5 "http://${PROMETHEUS_IP}:9090/api/v1/targets" 2>/dev/null |
                    python3 -c '
import json,sys
try:
 d=json.load(sys.stdin)
 a=d.get("data",{}).get("activeTargets",[])
 ok=any(t.get("labels",{}).get("job")=="proxmox" and t.get("health")=="up" for t in a)
 raise SystemExit(0 if ok else 1)
except Exception:
 raise SystemExit(1)
'
                then
                    prom_pve_ok=1
                    break
                fi
                sleep 2
            done
            (( prom_pve_ok == 1 )) || die "Monitoring: Prometheus sieht den Proxmox-Exporter nicht als UP."
            ok "Prometheus -> PVE Exporter -> Proxmox ist vollständig verbunden."
        fi

        if (( INSTALL_PIHOLE )); then
            local prom_pihole_ok=0
            for _ in $(seq 1 45); do
                if curl -fsS --max-time 5 "http://${PROMETHEUS_IP}:9090/api/v1/targets" 2>/dev/null |
                    python3 -c '
import json,sys
try:
 d=json.load(sys.stdin)
 a=d.get("data",{}).get("activeTargets",[])
 ok=any(t.get("labels",{}).get("job")=="pihole" and t.get("health")=="up" for t in a)
 raise SystemExit(0 if ok else 1)
except Exception:
 raise SystemExit(1)
'
                then
                    prom_pihole_ok=1
                    break
                fi
                sleep 2
            done
            (( prom_pihole_ok == 1 )) || die "Monitoring: Prometheus sieht den Pi-hole-Exporter nicht als UP."
            ok "Prometheus -> Pi-hole Exporter ist vollständig verbunden."
        fi
    fi

    if (( INSTALL_GRAFANA && INSTALL_PROMETHEUS )); then
        pct exec "$GRAFANA_ID" -- env PROMETHEUS_IP="$PROMETHEUS_IP" bash -lc '
            set -Eeuo pipefail
            install -d -m 0755 /etc/grafana/provisioning/datasources
            cat > /etc/grafana/provisioning/datasources/proxmox-prometheus-v107.yaml <<EOF
apiVersion: 1
datasources:
  - name: Prometheus
    uid: prometheus-v107
    type: prometheus
    access: proxy
    url: http://${PROMETHEUS_IP}:9090
    isDefault: true
    editable: true
EOF
            systemctl restart grafana-server
            systemctl is-active --quiet grafana-server
        '

        local grafana_ok=0
        for _ in $(seq 1 30); do
            if curl -fsS --max-time 5 -u "admin:${GRAFANA_ADMIN_PASS}" \
                "http://${GRAFANA_IP}:3000/api/datasources/uid/prometheus-v107" 2>/dev/null |
                grep -q '"type":"prometheus"'; then
                grafana_ok=1
                break
            fi
            sleep 2
        done
        (( grafana_ok == 1 )) || die "Monitoring: Grafana Prometheus-Datasource wurde nicht erfolgreich provisioniert."
        ok "Grafana -> Prometheus Datasource ist vollständig verbunden."
    fi
}

configure_pbs_native_tls_v88() {
    local ctid="$1"
    local ip="$2"
    local hostname="proxmox-backup-server"
    local cert_dir cert key

    cert_dir="$(mktemp -d "/tmp/pbs-native-cert-${ctid}.XXXXXX")"
    read_issued_cert_pair_v68 "$ip" "$hostname" "$cert_dir" cert key

    pct push "$ctid" "$cert" /etc/proxmox-backup/proxy.pem -perms 0640 >/dev/null
    pct push "$ctid" "$key" /etc/proxmox-backup/proxy.key -perms 0640 >/dev/null
    rm -rf "$cert_dir"

    pct exec "$ctid" -- chown root:backup /etc/proxmox-backup/proxy.pem /etc/proxmox-backup/proxy.key
    pct exec "$ctid" -- systemctl reload proxmox-backup-proxy

    register_managed_tls_service_v88 "pbs-native" "$ctid" "Proxmox Backup Server" "$ip" "$hostname"
    ok "PBS bleibt nativ auf HTTPS-Port 8007 und nutzt das verwaltete Proxmox-Zertifikat."
}

install_proxmox_backup_server() {
    header "PROXMOX BACKUP SERVER INSTALLIEREN"

    install_community_generated_lxc \
        "Proxmox Backup Server" \
        "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/proxmox-backup-server.sh" \
        "$PBS_ID" "proxmox-backup-server" "$PBS_CIDR" \
        "$PBS_CORES" "$PBS_MEMORY" "$PBS_DISK" "$PBS_ROOT_PASS"

    configure_pbs_native_tls_v88 "$PBS_ID" "$PBS_IP"

    ok "Proxmox Backup Server installiert."
    echo "Web: https://${PBS_IP}:8007/"
    echo "Nativer PBS-Port 8007 bleibt erhalten."
    echo "Datastore muss anschließend in PBS eingerichtet werden."
}

