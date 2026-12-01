# =============================================================================
# V101 · OPTIMALE INSTALLATION · KOMPLETTER GUEST-RESET OHNE RÜCKFRAGE
# =============================================================================
# Löscht bewusst ALLE LXC und ALLE VMs. Persistente Installer-/Cache-Daten unter
# /home/img und /home/Data bleiben erhalten. Dadurch kann der optimale Stack
# anschließend mit festen IDs/IPs ab 101 vollständig neu aufgebaut werden.

optimal_install_reset_v100() {
    header "OPTIMALE INSTALLATION · GUEST-RESET"

    echo "${RED}${BOLD}V101 Optimalmodus: alle vorhandenen VMs und LXC werden jetzt ohne Rückfrage gelöscht.${RESET}"
    echo "Erhalten bleiben: /home/img, /home/Data, /home/backups, /home/diagnose."
    echo

    local id=""
    local ids=()

    mapfile -t ids < <(
        pct list 2>/dev/null |
        awk 'NR>1 && $1 ~ /^[0-9]+$/ {print $1}'
    )
    for id in "${ids[@]}"; do
        destroy_guest "$id"
    done

    ids=()
    mapfile -t ids < <(
        qm list 2>/dev/null |
        awk 'NR>1 && $1 ~ /^[0-9]+$/ {print $1}'
    )
    for id in "${ids[@]}"; do
        destroy_guest "$id"
    done

    RESET_DASHBOARD_DATA=1
    RESET_DASHBOARD_APP_ONLY=0
    RESERVED_IDS=()

    ok "Alle VMs/LXC entfernt. Persistente Cache-/Datenbereiche bleiben erhalten."
}

# =============================================================================
# V72 · PROXMOX AUF NULL
# =============================================================================
#
# Ziel:
#   - Proxmox VE selbst bleibt installiert.
#   - Netzwerk, Storage-Konfiguration und Proxmox-Pakete bleiben unangetastet.
#   - ALLE LXC und ALLE VMs werden gelöscht.
#   - Dashboard und vom Master auf dem Host installierte Hilfsdienste werden
#     entfernt.
#   - No-Subscription/Nag-Removal bleibt bewusst bestehen und wird erneut
#     angewendet.
#   - Persistente Benutzer-/Installer-Daten werden NICHT gelöscht:
#       /home/img
#       /home/Data
#       /home/backups
#       /home/diagnose
#       /root/passwort
#       /root/pw-*.txt (Legacy)
#
# Dieser Modus installiert anschließend NICHTS neu.
# =============================================================================

ensure_no_subscription_after_zero_v72() {
    local helper="/usr/local/bin/pve-remove-nag.sh"
    local apt_hook="/etc/apt/apt.conf.d/no-nag-script"

    mkdir -p /usr/local/bin /etc/apt/apt.conf.d

    if [[ ! -s "$helper" ]]; then
        cat > "$helper" <<'EOF'
#!/bin/sh
set -eu

WEB_JS="/usr/share/javascript/proxmox-widget-toolkit/proxmoxlib.js"

if [ -s "$WEB_JS" ] && ! grep -q "NoMoreNagging" "$WEB_JS"; then
    sed -i \
        -e '/data\.status/ s/!//' \
        -e '/data\.status/ s/active/NoMoreNagging/' \
        "$WEB_JS"
fi

# Proxmox UI-Patch: "HA State" in der Gast-/Template-Übersicht ist bei
# diesem Setup missverständlich, weil HA = Home Assistant verwendet wird.
# Nur das hamanaged-Statusfeld wird auf "PVE-Failover" umbenannt.
# Der DPkg-Hook führt diesen Patch nach pve-manager-Updates erneut aus.
PVE_MANAGER_JS="/usr/share/pve-manager/js/pvemanagerlib.js"

if [ -s "$PVE_MANAGER_JS" ] && command -v python3 >/dev/null 2>&1; then
    python3 - "$PVE_MANAGER_JS" <<'PVEFAILOVERPY'
import pathlib
import re
import sys

path = pathlib.Path(sys.argv[1])
try:
    source = path.read_text(encoding="utf-8")
except Exception:
    raise SystemExit(0)

pattern = re.compile(
    r"(itemId\s*:\s*[\"']hamanaged[\"']\s*,[\s\S]{0,800}?title\s*:\s*)gettext\(\s*[\"']HA State[\"']\s*\)",
    re.MULTILINE,
)

patched, count = pattern.subn(r"\1'PVE-Failover'", source)

if count and patched != source:
    path.write_text(patched, encoding="utf-8")
PVEFAILOVERPY
fi

MOBILE_TPL="/usr/share/pve-yew-mobile-gui/index.html.tpl"
MARKER="<!-- MANAGED BLOCK FOR MOBILE NAG -->"

if [ -f "$MOBILE_TPL" ] && ! grep -qF "$MARKER" "$MOBILE_TPL"; then
    cat >> "$MOBILE_TPL" <<'MOBILEEOF'
<!-- MANAGED BLOCK FOR MOBILE NAG -->
<script>
  function removeSubscriptionElements() {
    const dialogs = document.querySelectorAll('dialog.pwt-outer-dialog');

    dialogs.forEach(dialog => {
      const text = (dialog.textContent || '').toLowerCase();

      if (text.includes('subscription')) {
        dialog.remove();
      }
    });

    const cards = document.querySelectorAll(
      '.pwt-card.pwt-p-2.pwt-d-flex.pwt-interactive.pwt-justify-content-center'
    );

    cards.forEach(card => {
      const text = (card.textContent || '').toLowerCase();
      const hasButton = card.querySelector('button');

      if (!hasButton && text.includes('subscription')) {
        card.remove();
      }
    });
  }

  const observer = new MutationObserver(removeSubscriptionElements);

  observer.observe(
    document.body,
    {
      childList: true,
      subtree: true
    }
  );

  removeSubscriptionElements();

  setInterval(
    removeSubscriptionElements,
    300
  );

  setTimeout(
    () => {
      observer.disconnect();
    },
    10000
  );
</script>
MOBILEEOF
fi
EOF

        chmod 755 "$helper"
        chown root:root "$helper"
    fi

    cat > "$apt_hook" <<'EOF'
DPkg::Post-Invoke { "/usr/local/bin/pve-remove-nag.sh"; };
EOF

    chmod 644 "$apt_hook"
    chown root:root "$apt_hook"

    "$helper" || true

    systemctl restart pveproxy.service 2>/dev/null || true

    ok "No-Subscription/Nag-Removal bleibt aktiv."
}

remove_master_host_components_v72() {
    header "HOST-KOMPONENTEN DES MASTER-INSTALLERS ENTFERNEN"

    # Dashboard-Dienste sicher stoppen.
    systemctl disable --now pve-sensor-collector.timer 2>/dev/null || true
    systemctl disable --now pve-pihole-dns-sync.path 2>/dev/null || true
    systemctl disable --now pve-pihole-dns-sync.timer 2>/dev/null || true
    systemctl stop pve-pihole-dns-sync.service 2>/dev/null || true
    systemctl disable --now pve-sensor-web.service 2>/dev/null || true

    # Auto-Updater entfernen.
    systemctl disable --now proxmox-auto-updater.timer 2>/dev/null || true
    systemctl stop proxmox-auto-updater.service 2>/dev/null || true
    systemctl disable --now proxmox-master-tls-renew.timer 2>/dev/null || true
    systemctl stop proxmox-master-tls-renew.service 2>/dev/null || true

    # V74 OpenRGB Host-Steuerung entfernen.
    systemctl disable --now openrgb-proxmox-status.service 2>/dev/null || true
    systemctl disable --now openrgb-proxmox-boot.service 2>/dev/null || true
    systemctl disable --now openrgb-proxmox-server.service 2>/dev/null || true

    # Dashboard / Systemd / nginx / sudoers.
    rm -f \
        /etc/systemd/system/pve-sensor-collector.service \
        /etc/systemd/system/pve-sensor-collector.timer \
        /etc/systemd/system/pve-sensor-web.service \
        /etc/systemd/system/proxmox-auto-updater.service \
        /etc/systemd/system/proxmox-auto-updater.timer \
        /etc/systemd/system/proxmox-master-tls-renew.service \
        /etc/systemd/system/proxmox-master-tls-renew.timer \
        /etc/systemd/system/openrgb-proxmox-server.service \
        /etc/systemd/system/openrgb-proxmox-status.service \
        /etc/systemd/system/openrgb-proxmox-boot.service \
        /etc/nginx/sites-enabled/pve-sensor-dashboard \
        /etc/nginx/sites-available/pve-sensor-dashboard \
        /etc/sudoers.d/pve-sensor-dashboard \
        /etc/modules-load.d/pve-sensor-dashboard.conf

    rm -rf /etc/systemd/system/proxmox-auto-updater.timer.d

    # Master-Helfer entfernen.
    rm -f \
        /usr/local/sbin/pve-dashboard-set-code \
        /usr/local/sbin/pve-dashboard-link \
        /usr/local/sbin/pve-dashboard-settings-helper \
        /usr/local/sbin/pve-pihole-dns-sync \
        /usr/local/sbin/proxmox-auto-updater \
        /usr/local/sbin/proxmox-auto-updater-config \
        /usr/local/sbin/proxmox-pushover-config \
        /usr/local/sbin/proxmox-master-tls-renew \
        /usr/local/sbin/pihole-reset-password \
        /usr/local/sbin/pihole-ha-app-password \
        /usr/local/sbin/pihole-auth-manager \
        /usr/local/sbin/pihole-language \
        /usr/local/sbin/proxmox-openrgb \
        /usr/local/lib/openrgb-proxmox-status.py

    # OpenRGB-Konfiguration des Master-Installers entfernen.
    rm -f \
        /etc/openrgb-proxmox.conf \
        /etc/openrgb-proxmox-status.conf \
        /etc/modules-load.d/openrgb-proxmox.conf

    if dpkg-query -W -f='${Status}' openrgb 2>/dev/null | grep -q 'install ok installed'; then
        apt-get purge -y openrgb 2>/dev/null || true
    fi

    # Dashboard-Daten/Code entfernen.
    rm -rf \
        /opt/dashboard \
        /etc/pve-sensor-dashboard \
        /var/lib/pve-sensor-dashboard \
        /var/lib/pve-sensor-dashboard-web \
        /var/lib/pve-pihole-dns-sync \
        /etc/pve-pihole-dns-sync

    # Auto-Updater Laufzeitdaten/Secrets entfernen.
    rm -rf \
        /var/lib/proxmox-auto-updater \
        /home/diagnose/proxmox-auto-updater \
        /root/.config/proxmox-auto-updater

    # Dashboard-nginx-Logs entfernen.
    rm -f \
        /var/log/nginx/pve-sensor-dashboard.access.log \
        /var/log/nginx/pve-sensor-dashboard.error.log \
        /var/log/nginx/pve-sensor-dashboard.ssl.access.log \
        /var/log/nginx/pve-sensor-dashboard.ssl.error.log

    # Die persistente CA unter /home/Data bleibt erhalten.
    # Nur die Host-Trust-Kopie wird entfernt, damit der Host wieder möglichst
    # neutral ist.
    rm -f /usr/local/share/ca-certificates/proxmox-local-ca.crt
    update-ca-certificates >/dev/null 2>&1 || true

    systemctl daemon-reload

    if command -v nginx >/dev/null 2>&1; then
        nginx -t >/dev/null 2>&1 && \
            systemctl reload nginx 2>/dev/null || true
    fi

    # pve-monitor wird ausschließlich vom Dashboard benutzt.
    if id pve-monitor >/dev/null 2>&1; then
        userdel pve-monitor 2>/dev/null || true
    fi

    if getent group pve-monitor >/dev/null 2>&1; then
        groupdel pve-monitor 2>/dev/null || true
    fi

    ok "Installer-Hostdienste entfernt."
}


clean_local_vz_storage_v73() {
    header "LOKALE PROXMOX-DATENBEREICHE LEEREN"

    local dir=""
    local deleted_any=0

    for dir in \
        /var/lib/vz/template/iso \
        /var/lib/vz/dump \
        /var/lib/vz/images \
        /var/lib/vz/template/cache
    do
        if [[ ! -d "$dir" ]]; then
            echo "Überspringe (nicht vorhanden): $dir"
            continue
        fi

        echo "Leere: $dir"

        if find "$dir" -mindepth 1 -maxdepth 1 -print -quit | grep -q .; then
            find "$dir" -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +
            deleted_any=1
            ok "$dir wurde geleert."
        else
            echo "  Bereits leer."
        fi
    done

    if (( deleted_any == 0 )); then
        echo "Es waren keine zusätzlichen lokalen ISO/Backups/Images/Templates vorhanden."
    fi

    ok "Lokale Proxmox-Datenbereiche bereinigt."
}

proxmox_zero_v72() {
    header "PROXMOX AUF NULL"

    echo "${RED}${BOLD}ACHTUNG: MAXIMAL DESTRUKTIVER MODUS.${RESET}"
    echo
    echo "Dieser Punkt löscht:"
    echo "  - ALLE LXC-Container"
    echo "  - ALLE virtuellen Maschinen"
    echo "  - ALLE zugehörigen virtuellen Datenträger über qm/pct destroy"
    echo "  - /var/lib/vz/template/iso/*"
    echo "  - /var/lib/vz/dump/*"
    echo "  - /var/lib/vz/images/*"
    echo "  - /var/lib/vz/template/cache/*"
    echo "  - Server-Dashboard inkl. Historie, Layout, Links und Einstellungen"
    echo "  - Master-Auto-Updater inkl. Pushover-Konfiguration"
    echo "  - vom Master angelegte Dashboard-/Pi-hole-Hilfsprogramme"
    echo
    echo "Proxmox VE selbst bleibt installiert."
    echo
    echo "BEWUSST ERHALTEN:"
    echo "  - No-Subscription / Subscription-Nag-Removal"
    echo "  - Proxmox Netzwerk-Konfiguration"
    echo "  - Proxmox Storage-Konfiguration"
    echo "  - /home/img"
    echo "  - /home/Data inkl. Setup-Profile und Local-CA-Quelldateien"
    echo "  - /home/backups"
    echo "  - /home/diagnose"
    echo "  - /root/passwort (V107) + alte /root/pw-*.txt"
    echo
    echo "Danach wird NICHT automatisch neu installiert."
    echo "Der Host bleibt als leerer Proxmox-Host stehen."
    echo

    show_guests

    local confirm=""
    read -rp "Zur Bestätigung exakt 'NULL' eingeben: " confirm

    if [[ "$confirm" != "NULL" ]]; then
        warn "Proxmox-Auf-Null wurde abgebrochen."
        return 1
    fi

    echo
    echo "Letzte Abbruchmöglichkeit: STRG+C"
    echo

    local seconds
    for seconds in 5 4 3 2 1; do
        printf "\rLöschung startet in %s Sekunden ... " "$seconds"
        sleep 1
    done

    printf "\rStarte vollständige Gast-Bereinigung.       \n"
    echo

    # Kleine Host-Konfigurationssicherung, KEINE Gast-Datenträger und KEINE ISO-/Dump-Dateien.
    local backup="${BACKUP_ROOT}/proxmox-null-v72-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$backup"
    chmod 700 "$backup"

    for path in \
        /etc/pve-sensor-dashboard \
        /var/lib/pve-sensor-dashboard-web \
        /etc/systemd/system/pve-sensor-web.service \
        /etc/systemd/system/pve-pihole-dns-sync.service \
        /etc/systemd/system/pve-pihole-dns-sync.path \
        /etc/systemd/system/pve-pihole-dns-sync.timer \
        /etc/systemd/system/pve-sensor-collector.service \
        /etc/systemd/system/pve-sensor-collector.timer \
        /etc/systemd/system/proxmox-auto-updater.service \
        /etc/systemd/system/proxmox-auto-updater.timer \
        /etc/nginx/sites-available/pve-sensor-dashboard
    do
        [[ -e "$path" ]] || continue
        cp -a "$path" "$backup/" 2>/dev/null || true
    done

    local id=""
    local ids=()

    # 1. ALLE LXC.
    mapfile -t ids < <(
        pct list 2>/dev/null |
        awk 'NR>1 && $1 ~ /^[0-9]+$/ {print $1}'
    )

    for id in "${ids[@]}"; do
        destroy_guest "$id"
    done

    # 2. ALLE VMs.
    ids=()

    mapfile -t ids < <(
        qm list 2>/dev/null |
        awk 'NR>1 && $1 ~ /^[0-9]+$/ {print $1}'
    )

    for id in "${ids[@]}"; do
        destroy_guest "$id"
    done

    # 3. Lokale ISO-/Backup-/Image-/Template-Verzeichnisse bereinigen.
    clean_local_vz_storage_v73

    # 4. Host-Komponenten des Master-Installers entfernen.
    remove_master_host_components_v72

    # 5. No-Subscription explizit wieder sicherstellen.
    ensure_no_subscription_after_zero_v72

    echo
    header "PROXMOX IST AUF NULL"

    echo "Verbleibende Gäste:"
    echo

    local remaining_lxc=""
    local remaining_vm=""

    remaining_lxc="$(
        pct list 2>/dev/null |
        awk 'NR>1 && $1 ~ /^[0-9]+$/ {print $1}' |
        paste -sd, -
    )"

    remaining_vm="$(
        qm list 2>/dev/null |
        awk 'NR>1 && $1 ~ /^[0-9]+$/ {print $1}' |
        paste -sd, -
    )"

    if [[ -n "$remaining_lxc" || -n "$remaining_vm" ]]; then
        warn "Es sind noch Gäste vorhanden."
        [[ -n "$remaining_lxc" ]] && echo "  LXC: $remaining_lxc"
        [[ -n "$remaining_vm" ]] && echo "  VM:  $remaining_vm"
        return 1
    fi

    ok "Keine VM und kein LXC mehr vorhanden."
    ok "Proxmox VE selbst wurde nicht entfernt."
    ok "No-Subscription bleibt aktiv."

    echo
    echo "Erhaltene Daten:"
    echo "  /home/img"
    echo "  /home/Data"
    echo "  /home/backups"
    echo "  /home/diagnose"
    echo
    echo "Reset-Backup:"
    echo "  $backup"
    echo

    return 0
}



