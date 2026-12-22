# =============================================================================
# AUSFÜHRUNG
# =============================================================================

# Die vollständig ausgefüllte Konfiguration bereits VOR der eigentlichen
# Installation persistent sichern. So bleiben die Werte auch dann erhalten,
# wenn später ein Download oder Installationsschritt fehlschlägt.
if setup_profile_save_v64 setup; then
    ok "Setup-Konfiguration gespeichert: $SETUP_PROFILE_LAST_SETUP"
else
    warn "Setup-Konfiguration konnte nicht gespeichert werden."
fi

if (( TUI_AVAILABLE && ! OPTIMAL_INSTALL )); then
    whiptail         --backtitle "$TUI_BACKTITLE"         --title "INSTALLATION STARTET"         --ok-button "Starten"         --msgbox "Die Konfiguration ist abgeschlossen.

Nach dem Schließen dieses Fensters läuft die Installation im Terminal weiter. Fortschritt und Fehler bleiben dadurch vollständig sichtbar."         14 80
    clear 2>/dev/null || true
elif (( OPTIMAL_INSTALL )); then
    clear 2>/dev/null || true
    header "OPTIMALE INSTALLATION · AUTOMATISCHER START"
    info "Alle Standardwerte sind gesetzt; Installation startet ohne weitere Rückfrage."
fi

ui_progress_init "$(count_install_steps)"

run_install_step \
    "Proxmox WebUI vorbereiten · Subscription-Hinweis" \
    install_pve_subscription_nag_removal

if (( INSTALL_PAPERLESS || INSTALL_PIHOLE || INSTALL_NETALERTX ||
      INSTALL_UPTIME || INSTALL_VAULTWARDEN || INSTALL_CADDY || INSTALL_STIRLING ||
      INSTALL_NTFY || INSTALL_FORGEJO || INSTALL_SYNCTHING || INSTALL_SPEEDTEST ||
      INSTALL_SCRUTINY || INSTALL_MEALIE || INSTALL_KITCHENOWL )); then
    run_install_step \
        "Installationsbasis vorbereiten · Debian LXC Template" \
        prepare_lxc_template
fi

(( INSTALL_DASHBOARD )) && prepare_dashboard_update_mode_v152
(( INSTALL_DASHBOARD )) && prepare_dashboard_branding_v151
(( INSTALL_DASHBOARD )) && run_install_step "Server-Dashboard" install_dashboard
(( INSTALL_OS )) && run_install_step "Betriebssystem · ${OS_LABEL}" install_operating_system_v61
(( INSTALL_HA )) && run_install_step "Home Assistant OS" install_home_assistant
(( INSTALL_PAPERLESS )) && run_install_step "Paperless-ngx + Ollama" install_paperless

# V155: Dashboard-Updates verändern keine fremden Dienste.
# Paperless-Migration wird nicht automatisch ausgeführt.

(( INSTALL_PIHOLE )) && run_install_step "Pi-hole + Unbound" install_pihole
(( INSTALL_NETALERTX )) && run_install_step "NetAlertX" install_netalertx

(( INSTALL_UPTIME )) && run_install_step "Uptime Kuma" install_uptime_kuma
(( INSTALL_VAULTWARDEN )) && run_install_step "Vaultwarden" install_vaultwarden
(( INSTALL_CADDY )) && run_install_step "Caddy Reverse Proxy" install_caddy
(( INSTALL_STIRLING )) && run_install_step "Stirling PDF" install_stirling_pdf
(( INSTALL_NTFY )) && run_install_step "ntfy" install_ntfy
(( INSTALL_FORGEJO )) && run_install_step "Forgejo" install_forgejo
(( INSTALL_SYNCTHING )) && run_install_step "Syncthing" install_syncthing
(( INSTALL_SPEEDTEST )) && run_install_step "Speedtest Tracker" install_speedtest_tracker
(( INSTALL_SCRUTINY )) && run_install_step "Scrutiny" install_scrutiny
(( INSTALL_MEALIE )) && run_install_step "Mealie" install_mealie
(( INSTALL_KITCHENOWL )) && run_install_step "KitchenOwl" install_kitchenowl

(( INSTALL_PBS )) && run_install_step "Proxmox Backup Server" install_proxmox_backup_server
(( INSTALL_PULSE )) && run_pulse_install_step_v86
(( INSTALL_PVEUPS )) && run_install_step "PVE-UPS" install_pve_ups_community
(( INSTALL_SEMAPHORE )) && run_install_step "Semaphore" install_semaphore_v65
(( INSTALL_POCKETID )) && run_install_step "Pocket ID" install_pocketid_v65
(( INSTALL_PROMETHEUS )) && run_install_step "Prometheus" install_prometheus_v65
(( INSTALL_PVE_EXPORTER )) && run_install_step "Prometheus PVE Exporter" install_pve_exporter_v65
(( INSTALL_GRAFANA )) && run_install_step "Grafana" install_grafana_v65
(( INSTALL_PANGOLIN )) && run_install_step "Pangolin" install_pangolin_v65
(( INSTALL_NEWT )) && run_install_step "Newt" install_newt_v65
(( INSTALL_GATUS )) && run_install_step "Gatus" install_gatus_v65
(( INSTALL_HOMEPAGE )) && run_install_step "Homepage" install_homepage_v65
(( INSTALL_NPM )) && run_install_step "Nginx Proxy Manager" install_npm_v65
(( INSTALL_EMQX )) && run_install_step "EMQX MQTT Broker" install_emqx_v66
(( INSTALL_CROWDSEC )) && run_install_step "CrowdSec Add-on" install_crowdsec_addon_v65

if (( INSTALL_PROMETHEUS && INSTALL_PVE_EXPORTER || INSTALL_GRAFANA && INSTALL_PROMETHEUS )); then
    run_install_step "Monitoring-Stack verbinden · PVE Exporter · Prometheus · Grafana" configure_monitoring_stack_v107
fi

# Menü/Link-Manager bewusst erst am Ende:
# Dann können frisch installierte HA/Paperless/Pi-hole/NetAlertX-Instanzen
# automatisch in die Linkliste übernommen werden.
if (( INSTALL_DASHBOARD )); then
    ui_progress_step "Dashboard integrieren · Links · Kategorien · Einstellungen"
fi

(( INSTALL_DASHBOARD && ! DASHBOARD_FAST_UPDATE_V152 )) && install_dashboard_extras
(( INSTALL_DASHBOARD && ! DASHBOARD_FAST_UPDATE_V152 )) && install_dashboard_menu_sorting
(( INSTALL_DASHBOARD && ! DASHBOARD_FAST_UPDATE_V152 )) && install_dashboard_router_domain_fix
(( INSTALL_DASHBOARD && ! DASHBOARD_FAST_UPDATE_V152 )) && install_dashboard_router_top_link
(( INSTALL_DASHBOARD && ! DASHBOARD_FAST_UPDATE_V152 )) && install_dashboard_menu_editor_v4
(( INSTALL_DASHBOARD && ! DASHBOARD_FAST_UPDATE_V152 )) && install_dashboard_settings_v4
(( INSTALL_DASHBOARD && ! DASHBOARD_FAST_UPDATE_V152 )) && install_dashboard_settings_write_paths
# V69: TLS erst nach allen modernen Dashboard-Patches.
# Dadurch bleibt das Menü selbst bei einem TLS-Fehler auf dem aktuellen Stand.

# V42: ein Einstellungsfenster + Kategorien, ohne das Messdaten-Backend zu ersetzen.
(( INSTALL_DASHBOARD && ! DASHBOARD_FAST_UPDATE_V152 )) && install_dashboard_settings_hub_v42
(( INSTALL_DASHBOARD && ! DASHBOARD_FAST_UPDATE_V152 )) && install_dashboard_categories_v42
(( INSTALL_DASHBOARD && ! DASHBOARD_FAST_UPDATE_V152 )) && install_dashboard_category_assignment_v42
(( INSTALL_DASHBOARD && ! DASHBOARD_FAST_UPDATE_V152 )) && install_dashboard_menu_cleanup_v42

# Neue Zusatzdienste nach Installation/Update des Link-Managers sicher eintragen.
(( INSTALL_UPTIME )) && dashboard_link_upsert "Uptime Kuma" "https://${UPTIME_IP}/"
(( INSTALL_VAULTWARDEN )) && dashboard_link_upsert "Vaultwarden" "https://${VAULTWARDEN_IP}/"
(( INSTALL_CADDY )) && dashboard_link_upsert "Caddy Reverse Proxy" "http://${CADDY_IP}/"
(( INSTALL_STIRLING )) && dashboard_link_upsert "Stirling PDF" "https://${STIRLING_IP}/"
(( INSTALL_NTFY )) && dashboard_link_upsert "ntfy" "https://${NTFY_IP}/"
(( INSTALL_FORGEJO )) && dashboard_link_upsert "Forgejo" "https://${FORGEJO_IP}/"
(( INSTALL_SYNCTHING )) && dashboard_link_upsert "Syncthing" "https://${SYNCTHING_IP}/"
(( INSTALL_SPEEDTEST )) && dashboard_link_upsert "Speedtest Tracker" "https://${SPEEDTEST_IP}/"
(( INSTALL_SCRUTINY )) && dashboard_link_upsert "Scrutiny" "https://${SCRUTINY_IP}/"
(( INSTALL_MEALIE )) && dashboard_link_upsert "Mealie" "https://${MEALIE_IP}/"
(( INSTALL_KITCHENOWL )) && dashboard_link_upsert "KitchenOwl" "https://${KITCHENOWL_IP}/"
(( INSTALL_PBS )) && dashboard_link_upsert "Proxmox Backup Server" "https://${PBS_IP}:8007/"
(( INSTALL_PULSE )) && dashboard_link_upsert "Pulse" "https://${PULSE_IP}/"
(( PVEUPS_INSTALLED )) && dashboard_link_upsert "PVE-UPS" "https://${PVEUPS_IP}/"
(( INSTALL_SEMAPHORE )) && dashboard_link_upsert "Semaphore" "https://${SEMAPHORE_IP}/"
(( INSTALL_POCKETID )) && dashboard_link_upsert "Pocket ID" "https://${POCKETID_IP}/"
(( INSTALL_PROMETHEUS )) && dashboard_link_upsert "Prometheus" "https://${PROMETHEUS_IP}/"
(( INSTALL_PVE_EXPORTER )) && dashboard_link_upsert "Prometheus PVE Exporter" "https://${PVE_EXPORTER_IP}/"
(( INSTALL_GRAFANA )) && dashboard_link_upsert "Grafana" "https://${GRAFANA_IP}/"
(( INSTALL_PANGOLIN )) && dashboard_link_upsert "Pangolin" "http://${PANGOLIN_IP}:3002/"
(( INSTALL_GATUS )) && dashboard_link_upsert "Gatus" "https://${GATUS_IP}/"
(( INSTALL_HOMEPAGE )) && dashboard_link_upsert "Homepage" "https://${HOMEPAGE_IP}/"
(( INSTALL_NPM )) && dashboard_link_upsert "Nginx Proxy Manager" "http://${NPM_IP}:81/"
(( INSTALL_EMQX )) && dashboard_link_upsert "EMQX MQTT" "https://${EMQX_IP}/"

# V134: Bei Dashboard-Updates vorhandene bekannte Web-CTs erneut erkennen.
# Nur fehlende Links werden ergänzt; manuelle/bestehende Links bleiben erhalten.
if (( INSTALL_DASHBOARD )) || [[ -f /opt/dashboard/static/index.html ]]; then
    dashboard_reconcile_existing_guests_v134
fi

if (( INSTALL_DASHBOARD )); then
    python3 - <<'PYROUTERFINAL'
from pathlib import Path
import json

p = Path("/var/lib/pve-sensor-dashboard-web/links.json")

try:
    links = json.loads(p.read_text(encoding="utf-8"))
except Exception:
    links = []

if isinstance(links, list):
    router = [x for x in links if isinstance(x, dict) and x.get("id") == "router"]
    rest = [x for x in links if not (isinstance(x, dict) and x.get("id") == "router")]
    if router:
        p.write_text(
            json.dumps(router[:1] + rest, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
PYROUTERFINAL
    chown pve-monitor:pve-monitor /var/lib/pve-sensor-dashboard-web/links.json 2>/dev/null || true
    chmod 600 /var/lib/pve-sensor-dashboard-web/links.json 2>/dev/null || true
fi

# Erst jetzt sind Basis- und optionale Webseiten vollständig bekannt.
# Bei einem bereits installierten Dashboard Kategorien auch dann aktualisieren,
# wenn in diesem Lauf nur PBS/Pulse/PVE-UPS ergänzt wurden.
if (( INSTALL_DASHBOARD && ! DASHBOARD_FAST_UPDATE_V152 )) || {
    (( ! INSTALL_DASHBOARD )) &&
    [[ -f /opt/dashboard/static/index.html ]] &&
    [[ -f /var/lib/pve-sensor-dashboard-web/categories.json ]];
}; then
    install_dashboard_default_categories_v42
elif (( INSTALL_DASHBOARD && DASHBOARD_FAST_UPDATE_V152 )); then
    info "Dashboard V152: vorhandene Kategorien unverändert übernommen."
fi

# V53: Mainboard-Karte durch USV/NAS ersetzen.
# Bei frisch installiertem PVE-UPS dessen tatsächlich gewählte IP verwenden.
# Bei bestehender Installation Standardquelle 192.168.178.111 verwenden.
if (( INSTALL_DASHBOARD )) || [[ -f /opt/dashboard/static/index.html ]]; then
    if (( ! INSTALL_DASHBOARD || ! DASHBOARD_FAST_UPDATE_V152 )); then
        install_dashboard_ups_card_v53
        install_dashboard_ups_settings_v55
        install_dashboard_ups_ui_fix_v56
        install_dashboard_settings_remember_v57
        install_dashboard_layout_editor_v71
        install_dashboard_pihole_settings_v78
        install_dashboard_pihole_menu_fix_v80
        install_dashboard_settings_panels_host_v81
    else
        ok "Dashboard V152: historische UI-Migrationen V53–V81 übersprungen."
    fi

    (( INSTALL_DASHBOARD )) && install_dashboard_branding_v154
    install_installer_update_dashboard_v155 || warn "Installer-Monitor Dashboard-Anzeige fehlt."
    if (( INSTALL_DASHBOARD )); then
        python3 - "$TOOLS_REF" <<'PVE_DASHBOARD_V181'
import importlib.machinery, importlib.util, sys
from pathlib import Path
loader=importlib.machinery.SourceFileLoader("managed", "/usr/local/sbin/proxmox-managed-updates")
spec=importlib.util.spec_from_loader(loader.name,loader)
mod=importlib.util.module_from_spec(spec)
loader.exec_module(mod)
ref=sys.argv[1]
def download(path): return mod.request(mod.RAW+ref+"/"+path)
index=mod.DASH/"index.html"
css=download("dashboard/branding-v154.css").decode()
js=download("dashboard/branding-v154.js").decode()
collector=mod.DASH.parent/"collector.py"
mod.safe_file(collector)
mod.replace_files([
    (index,mod.dashboard_payload(index.read_text(),css,js).encode()),
    (collector,mod.patch_dashboard_collector(collector.read_text()).encode()),
],"dashboard-v181")
mod.install_dashboard_ping(download)
PVE_DASHBOARD_V181
    fi
fi

# V69:
# Erst muss die moderne Dashboard-Oberfläche vollständig vorhanden sein.
# Danach wird TLS/443 eingerichtet.
if (( INSTALL_DASHBOARD )); then
    validate_dashboard_final_state_v69 ||         die "Dashboard-UI ist nicht vollständig. TLS wird nicht angewendet."

    configure_dashboard_dual_ports_v65

    # V95: PVE-UPS bleibt eigenständig auf HTTPS/443; /usv ist nur ein
    # stabiler Dashboard-Kurzpfad (Redirect), kein fehleranfälliger Subpath-Proxy.
    install_dashboard_usv_shortcut_v95

    # TLS darf die fertige UI nicht verändern oder zurücksetzen.
    validate_dashboard_final_state_v69 ||         die "Dashboard-UI wurde nach TLS unerwartet verändert."
fi

# V145: Designpakete ganz am Ende nach allen UI-Patches anwenden.
# Eine vorher gewählte Ansicht bleibt auch nach Dashboard-Updates aktiv.
if (( INSTALL_DASHBOARD )); then
    if install_proxmox_dashboard_view_manager_v1; then
        /usr/local/sbin/proxmox-dashboard-views --install ||
            die "Dashboard-Ansichten konnten nicht installiert werden."
    else
        die "Dashboard-Ansichtsauswahl konnte nicht geladen werden."
    fi
fi

# V176: Zeitzonen des laufenden verwalteten Linux-Stacks an den Host angleichen.
if [[ -f /usr/local/sbin/proxmox-managed-updates ]]; then
    python3 - <<'PVE_TIMEZONE_V176' || warn "Zeitzonenabgleich unvollständig; Diagnose prüfen."
import importlib.machinery, importlib.util
loader=importlib.machinery.SourceFileLoader("managed", "/usr/local/sbin/proxmox-managed-updates")
spec=importlib.util.spec_from_loader(loader.name,loader)
mod=importlib.util.module_from_spec(spec)
loader.exec_module(mod)
mod.install_timezone_timer()
mod.run(["systemctl","start","proxmox-timezone-sync.service"],capture_output=True)
PVE_TIMEZONE_V176
fi

# V146: Eine bereits konfigurierte externe URL-Struktur nach Installationen
# erneut auf die aktuellen Gast-IP-Adressen und App-Basis-URLs anwenden.
# Fehler sind hier nicht fatal, z. B. wenn DNS/Portfreigabe noch vorbereitet wird.
if [[ -s /home/Data/proxmox-installer/external-urls/config.json &&
      -x /usr/local/sbin/proxmox-external-urls ]]; then
    if ! /usr/local/sbin/proxmox-external-urls --reapply; then
        warn "Externe URLs konnten nicht vollständig erneut angewendet werden. /home/diagnose/external-urls prüfen."
    fi
fi

# =============================================================================
# V107 · ABSCHLIESSENDE LAUFZEITPRÜFUNG
# =============================================================================

if ! final_install_validation_v107; then
    persist_install_secrets_v107 || true
    die "Der finale Funktionstest hat Fehler gefunden. Das Setup wird NICHT als erfolgreich gespeichert. Bitte die ausgegebenen FINALTEST-Meldungen prüfen."
fi

# =============================================================================
# SETUP-PROFIL · ERFOLGREICHER STAND
# =============================================================================

if setup_profile_save_v64 success; then
    ok "Erfolgreiches Setup-Profil gespeichert: $SETUP_PROFILE_LAST_SUCCESS"
else
    warn "Erfolgreiches Setup-Profil konnte nicht gespeichert werden."
fi

# =============================================================================
# PASSWÖRTER / ÜBERSICHT / ABSCHLUSS
# =============================================================================

# V107: Passwörter/Tokens liegen nicht mehr gesammelt in einer großen Datei.
# Jede Zugangsinformation hat ihre eigene Datei unter /root/passwort. Die Variable
# PASSWORD_FILE zeigt auf einen Index, der ausschließlich Dateipfade enthält.
persist_install_secrets_v107

OVERVIEW_FILE="/root/PROXMOX-MODULAR-INSTALL-CREDENTIALS.txt"


# ------------------------------------------------------------------
# Normale Installationsübersicht / Logs
# KEINE Klartext-Passwörter hier speichern.
# ------------------------------------------------------------------

{
    echo "Proxmox Modular Installer"
    echo "Erstellt: $(date)"
    echo "Host: $(hostname)"
    echo
    echo "Passwörter / Sicherheitscodes:"
    echo "  $PASSWORD_FILE"
    echo

    if (( INSTALL_DASHBOARD )); then
        echo "=================================================="
        echo "Dashboard"
        echo "=================================================="
        echo "URL: https://${DASHBOARD_IP}/"
        echo "Normale Seite: kein Login"
        echo "Power-Aktionen: Steuer-Code erforderlich"
        echo "Steuer-Code: siehe $PASSWORD_FILE"
        echo "Code neu setzen: pve-dashboard-set-code"
        echo "Service-Links anzeigen: pve-dashboard-link list"
        echo "Service-Link hinzufügen: pve-dashboard-link add NAME URL"
        echo "Service-Link sortieren: pve-dashboard-link move NAME POSITION"
        echo "Link-Importdatei: /root/pve-dashboard-links-beispiel.txt"
        echo
    fi

    if (( INSTALL_OS )); then
        echo "=================================================="
        echo "Betriebssystem · ${OS_LABEL}"
        echo "=================================================="
        echo "VM-ID: $OS_ID"
        echo "VM-Name: $OS_NAME"
        echo "Profil: $([[ "$OS_MODE" == "desktop" ]] && echo "mit Grafik" || echo "ohne Grafik")"
        echo "CPU: $OS_CORES"
        echo "RAM: $((OS_MEMORY / 1024)) GB"
        echo "Disk: $OS_DISK GB"

        if [[ -n "$OS_IP" ]]; then
            echo "IP: $OS_IP"
            echo "Zugang: siehe $PASSWORD_FILE"
        else
            echo "Installation: ISO / Proxmox-Konsole"
        fi

        echo
    fi

    if (( INSTALL_HA )); then
        echo "=================================================="
        echo "Home Assistant"
        echo "=================================================="
        echo "VM-ID: $HA_ID"
        echo "IP: $HA_IP"
        echo "URL: http://${HA_IP}:8123/"
        echo "Port: 8123"
        echo "System-Disk: ${HA_DISK} GB"
        echo "Login wird innerhalb Home Assistant angelegt."
        echo
    fi

    if (( INSTALL_PAPERLESS )); then
        echo "=================================================="
        echo "Paperless + Ollama"
        echo "=================================================="
        echo "CT-ID: $PL_ID"
        echo "URL: https://${PAPERLESS_IP}/"
        echo "Benutzer: $PAPERLESS_USER"
        echo "Passwort: siehe $PASSWORD_FILE"
        echo "LLM: $OLLAMA_MODEL"
        echo "Embedding: $OLLAMA_EMBED_MODEL"
        echo
    fi

    if (( INSTALL_PIHOLE )); then
        echo "=================================================="
        echo "Pi-hole + Unbound"
        echo "=================================================="
        echo "CT-ID: $PH_ID"
        echo "Web: http://${PIHOLE_IP}/admin"
        echo "DNS: $PIHOLE_IP"
        echo "Web/API-Passwort: siehe $PASSWORD_FILE"
        echo "HA App-Passwort: siehe $PASSWORD_FILE"
        echo "Authentifizierung: pihole-auth-manager"
        echo "Web/API-Passwort ändern: pihole-reset-password"
        echo "HA App-Passwort neu erzeugen: pihole-ha-app-password"
        echo "HA Integration: Host $PIHOLE_IP · Port 80 · Location /admin · SSL AUS"
        echo "Sprache: $PIHOLE_LANG"
        echo "Sprache umstellen: pihole-language"
        echo "Unbound: 127.0.0.1#5335"
        echo "Prometheus Exporter: http://${PIHOLE_IP}:9617/metrics"
        echo
    fi

    if (( INSTALL_NETALERTX )); then
        echo "=================================================="
        echo "NetAlertX"
        echo "=================================================="
        echo "CT-ID: $NAX_ID"
        echo "Web: https://${NETALERTX_IP}/"
        echo "Web-Port: 80 (nginx -> 20211)"
        echo "NetAlertX intern: 20211"
        echo "GraphQL-Backend: separater Port 20212"
        echo "Scan-Netz: $NETALERTX_SUBNET"
        echo "Daten: /opt/netalertx/data im CT"
        echo
    fi

    if (( INSTALL_UPTIME )); then
        echo "Uptime Kuma: CT $UPTIME_ID | https://${UPTIME_IP}/ | Monitoring | Daten: /home/Data/uptime-kuma"
    fi
    if (( INSTALL_VAULTWARDEN )); then
        echo "Vaultwarden: CT $VAULTWARDEN_ID | https://${VAULTWARDEN_IP}/ | Passwort siehe $PASSWORD_FILE"
    fi
    if (( INSTALL_CADDY )); then
        echo "Caddy: CT $CADDY_ID | http://${CADDY_IP}/ | /opt/caddy/Caddyfile"
    fi
    if (( INSTALL_STIRLING )); then
        echo "Stirling PDF: CT $STIRLING_ID | https://${STIRLING_IP}/ | Login siehe $PASSWORD_FILE"
    fi
    if (( INSTALL_NTFY )); then
        echo "ntfy: CT $NTFY_ID | https://${NTFY_IP}/ | Push-Benachrichtigungen"
    fi
    if (( INSTALL_FORGEJO )); then
        echo "Forgejo: CT $FORGEJO_ID | https://${FORGEJO_IP}/ | SSH-Port 222"
    fi
    if (( INSTALL_SYNCTHING )); then
        echo "Syncthing: CT $SYNCTHING_ID | https://${SYNCTHING_IP}/"
    fi
    if (( INSTALL_SPEEDTEST )); then
        echo "Speedtest Tracker: CT $SPEEDTEST_ID | https://${SPEEDTEST_IP}/ | Login siehe $PASSWORD_FILE"
    fi
    if (( INSTALL_SCRUTINY )); then
        echo "Scrutiny: CT $SCRUTINY_ID | https://${SCRUTINY_IP}/ | Proxmox Collector alle 15 Minuten"
    fi
    if (( INSTALL_MEALIE )); then
        echo "Mealie: CT $MEALIE_ID | https://${MEALIE_IP}/ | Erstlogin siehe $PASSWORD_FILE"
    fi
    if (( INSTALL_PBS )); then
        echo "Proxmox Backup Server: CT $PBS_ID | https://${PBS_IP}:8007/ | Passwort siehe $PASSWORD_FILE | Datastore noch konfigurieren"
    fi
    if (( INSTALL_PULSE )); then
        echo "Pulse: CT $PULSE_ID | https://${PULSE_IP}/ | Admin/API-Zugang siehe $PASSWORD_FILE | PVE auto=$PULSE_PVE_REGISTERED | PBS auto=$PULSE_PBS_REGISTERED"
    fi
    if (( PVEUPS_INSTALLED )); then
        echo "PVE-UPS: CT $PVEUPS_ID | https://${PVEUPS_IP}/ | NUT/API-Setup erforderlich"
    elif (( PVEUPS_SKIPPED )); then
        echo "PVE-UPS: übersprungen; Community-Script aktuell nicht freigegeben/Status nicht erreichbar"
    fi

} > "$OVERVIEW_FILE"

chmod 600 "$OVERVIEW_FILE"
chown root:root "$OVERVIEW_FILE"

# V183: configure new supported LXC guests during this installation run;
# HAOS may already have the ULA from its first-boot profile.
if [[ -f /root/.config/proxmox-auto-updater/local-ipv6.json ]]; then
    /usr/local/sbin/proxmox-managed-updates --ipv6-sync ||
        warn "IPv6-Synchronisierung nicht vollständig; Ausgabe prüfen."
fi

header "INSTALLATION ABGESCHLOSSEN"

echo "${GREEN}${BOLD}Alle ausgewählten Installationsschritte wurden beendet.${RESET}"
echo

if (( INSTALL_OS )); then
    ui_section "Betriebssystem"
    ui_kv "System" "$OS_LABEL"
    ui_kv "VM" "${OS_ID} · ${OS_NAME}"
    ui_kv "Profil" "$([[ "$OS_MODE" == "desktop" ]] && echo "mit Grafik" || echo "ohne Grafik")"
    ui_kv "CPU / RAM" "${OS_CORES} Kerne / $((OS_MEMORY / 1024)) GB"
    ui_kv "Disk" "${OS_DISK} GB"

    if [[ -n "$OS_IP" ]]; then
        ui_kv "IP" "$OS_IP"
        ui_kv "Zugang" "siehe $PASSWORD_FILE"
    else
        ui_kv "Setup" "in der Proxmox-Konsole fortsetzen"
    fi

    ui_section_end
    echo
fi

ui_section "Weboberflächen"

(( INSTALL_DASHBOARD )) && ui_kv "Dashboard" "https://${DASHBOARD_IP}/ · HTTP → HTTPS"
(( INSTALL_HA )) && ui_kv "Home Assistant" "http://${HA_IP}:8123/ · HAOS nativ"
(( INSTALL_PAPERLESS )) && ui_kv "Paperless" "https://${PAPERLESS_IP}/"
(( INSTALL_PIHOLE )) && ui_kv "Pi-hole" "http://${PIHOLE_IP}/admin"
(( INSTALL_NETALERTX )) && ui_kv "NetAlertX" "https://${NETALERTX_IP}/"
(( INSTALL_UPTIME )) && ui_kv "Uptime Kuma" "https://${UPTIME_IP}/"
(( INSTALL_VAULTWARDEN )) && ui_kv "Vaultwarden" "https://${VAULTWARDEN_IP}/"
(( INSTALL_CADDY )) && ui_kv "Caddy" "http://${CADDY_IP}/"
(( INSTALL_STIRLING )) && ui_kv "Stirling PDF" "https://${STIRLING_IP}/"
(( INSTALL_NTFY )) && ui_kv "ntfy" "https://${NTFY_IP}/"
(( INSTALL_FORGEJO )) && ui_kv "Forgejo" "https://${FORGEJO_IP}/"
(( INSTALL_SYNCTHING )) && ui_kv "Syncthing" "https://${SYNCTHING_IP}/"
(( INSTALL_SPEEDTEST )) && ui_kv "Speedtest" "https://${SPEEDTEST_IP}/"
(( INSTALL_SCRUTINY )) && ui_kv "Scrutiny" "https://${SCRUTINY_IP}/"
(( INSTALL_MEALIE )) && ui_kv "Mealie" "https://${MEALIE_IP}/"
(( INSTALL_KITCHENOWL )) && ui_kv "KitchenOwl" "https://${KITCHENOWL_IP}/"
(( INSTALL_PBS )) && ui_kv "PBS" "https://${PBS_IP}:8007/"
(( INSTALL_PULSE )) && ui_kv "Pulse" "https://${PULSE_IP}/"
(( PVEUPS_INSTALLED )) && ui_kv "PVE-UPS" "https://${PVEUPS_IP}/ · HTTP → HTTPS"
(( INSTALL_SEMAPHORE )) && ui_kv "Semaphore" "https://${SEMAPHORE_IP}/ · HTTP → HTTPS"
(( INSTALL_POCKETID )) && ui_kv "Pocket ID" "https://${POCKETID_IP}/"
(( INSTALL_PROMETHEUS )) && ui_kv "Prometheus" "https://${PROMETHEUS_IP}/ · HTTP → HTTPS"
(( INSTALL_PVE_EXPORTER )) && ui_kv "PVE Exporter" "https://${PVE_EXPORTER_IP}/ · HTTP → HTTPS"
(( INSTALL_GRAFANA )) && ui_kv "Grafana" "https://${GRAFANA_IP}/ · HTTP → HTTPS"
(( INSTALL_PANGOLIN )) && ui_kv "Pangolin" "http://${PANGOLIN_IP}:3002/ · HTTPS 443 produktiv"
(( INSTALL_GATUS )) && ui_kv "Gatus" "https://${GATUS_IP}/ · HTTP → HTTPS"
(( INSTALL_HOMEPAGE )) && ui_kv "Homepage" "https://${HOMEPAGE_IP}/ · HTTP → HTTPS"
(( INSTALL_NPM )) && ui_kv "NPM Admin" "http://${NPM_IP}:81/ · Proxy 80/443"
(( INSTALL_EMQX )) && ui_kv "EMQX Dashboard" "https://${EMQX_IP}/ · HTTP → HTTPS"
(( INSTALL_EMQX )) && ui_kv "EMQX MQTT" "1883 · MQTTS 8883 · WS 8083 · WSS 8084"

ui_section_end
echo

ui_section "Wichtige Dateien & Befehle"
ui_kv "Passwörter" "$PASSWORD_FILE"
ui_kv "Übersicht" "$OVERVIEW_FILE"
ui_kv "Passwort-Tool" "proxmox-passwoerter"
ui_kv "Auto-Updater" "proxmox-auto-updater-config"
ui_kv "Pushover" "proxmox-pushover-config"
ui_kv "Setup-Profile" "Hauptmenü → 17"
(( INSTALL_PIHOLE )) && ui_kv "Pi-hole PW" "pihole-reset-password"
(( INSTALL_PIHOLE )) && ui_kv "Pi-hole Sprache" "pihole-language"
ui_section_end
echo

ui_section "Persistenz"
ui_kv "Downloads" "/home/downloads"
ui_kv "Image-Cache" "/home/img"
ui_kv "App-Daten" "/home/Data"
ui_kv "Backups" "/home/backups/"
ui_kv "Diagnosen" "/home/diagnose/"
ui_kv "Setup zuletzt" "/home/Data/proxmox-installer/last-setup.json"
ui_kv "Setup erfolgreich" "/home/Data/proxmox-installer/last-success.json"
ui_kv "Setup-Historie" "/home/Data/proxmox-installer/profiles/"
ui_kv "Lokale TLS-CA" "/home/Data/proxmox-installer/tls/proxmox-local-ca.crt"
(( INSTALL_PAPERLESS && PAPERLESS_EXTERNAL_STORAGE )) && ui_kv "Paperless NAS" "${PAPERLESS_NAS_IP}:${PAPERLESS_NAS_PATH} → CT ${PL_ID}:${PAPERLESS_NAS_MOUNT}"
ui_note "Setup-Profile können aus /home/Data, von beliebigen Dateipfaden oder per HTTP/HTTPS geladen werden."
ui_note "Passwörter, Tokens und Sicherheitscodes werden nicht in Setup-Profilen gespeichert."
ui_note "\"KOMPLETT NEU\" löscht /home/img und /home/Data nicht."
ui_section_end
echo

ui_section "Proxmox WebUI"
ui_kv "Subscription" "Hinweis automatisch entfernt"
ui_kv "Update-Schutz" "DPkg-Hook wendet Patch nach Paketupdates erneut an"
ui_section_end
echo

if (( INSTALL_DASHBOARD )); then
    ui_section "Dashboard"
    ui_kv "Einstellungen" "☰ Menü → ⚙ Einstellungen"
    ui_kv "Reiter" "Webseitenverwaltung · Kategorien · Dashboard"
    ui_kv "Intern" "Proxmox + Fritz!Box · geschlossen/aufklappbar"
    ui_kv "Basics" "Basisdienste + PBS · immer geöffnet"
    ui_kv "Extras" "Zusatzdienste + Pulse/PVE-UPS · geschlossen/aufklappbar"
    ui_kv "Code setzen" "pve-dashboard-set-code"
    ui_kv "Links" "pve-dashboard-link list"
    ui_kv "API-Test" "curl http://127.0.0.1:9105/api/current"
    ui_section_end
    echo
fi

if (( INSTALL_PULSE )); then
    ui_section "Pulse · fertig eingerichtet"
    ui_kv "Web" "https://${PULSE_IP}/"
    ui_kv "Admin" "$PULSE_ADMIN_USER"
    ui_kv "Zugang" "Passwort/API-Token siehe $PASSWORD_FILE"
    ui_kv "Proxmox" "$([[ "$PULSE_PVE_REGISTERED" -eq 1 ]] && echo automatisch registriert || echo Registrierung prüfen)"
    if (( INSTALL_PBS )); then
        ui_kv "PBS" "$([[ "$PULSE_PBS_REGISTERED" -eq 1 ]] && echo automatisch registriert || echo Registrierung prüfen)"
    fi
    ui_note "API-only ist absichtlich gewählt: kein zusätzlicher Pulse-Agent auf dem PVE-Host."
    ui_note "Agent später nur ergänzen, wenn SMART/Temperaturen/ZFS/Ceph/mdadm aus Pulse benötigt werden."
    ui_section_end
    echo
fi

if (( INSTALL_PBS )); then
    ui_section "PBS · nächster Schritt"
    ui_warn_line "Der 128-GB-LXC ist das PBS-System, nicht dein endgültiger Backup-Datastore."
    ui_note "Webzugriff nativ: https://${PBS_IP}:8007/ · verwaltetes Proxmox-Zertifikat."
    ui_note "NAS/NFS-Datastore anschließend in PBS einrichten."
    ui_section_end
    echo
fi

if (( INSTALL_PVEUPS )); then
    ui_section "PVE-UPS · nächster Schritt"
    ui_note "Webzugriff extern: https://${PVEUPS_IP}/ · HTTP wird auf HTTPS umgeleitet · Backend intern HTTP 8080."
    if (( INSTALL_DASHBOARD )); then
        ui_note "Dashboard-Kurzpfad: https://${DASHBOARD_IP}/usv · Redirect auf die PVE-UPS-Weboberfläche."
    fi
    ui_note "NAS als NUT-Server eintragen · TCP 3493."
    ui_note "Proxmox API-Token konfigurieren."
    ui_note "Zuerst Dry-Run testen, danach ARMED aktivieren."
    ui_section_end
    echo
elif (( PVEUPS_SKIPPED )); then
    ui_section "PVE-UPS"
    ui_warn_line "Installation wurde wegen Community-Scripts-Verfügbarkeitsprüfung übersprungen."
    ui_section_end
    echo
fi

if (( INSTALL_PIHOLE )); then
    ui_section "Pi-hole · DNS"
    ui_note "Wenn der Test erfolgreich ist, kannst du in der Fritz!Box"
    ui_kv "Lokaler DNS" "$PIHOLE_IP"
    ui_section_end
    echo
fi

echo "${GREEN}${BOLD}╔══════════════════════════════════════════════════════════════════════╗${RESET}"
echo "${GREEN}${BOLD}║  ✓  INSTALLER ERFOLGREICH BEENDET                                  ║${RESET}"
echo "${GREEN}${BOLD}╚══════════════════════════════════════════════════════════════════════╝${RESET}"
echo

if (( TUI_AVAILABLE )); then
    tui_msgbox \
        "INSTALLATION ABGESCHLOSSEN" \
        "Alle ausgewählten Installationsschritte wurden beendet.

Passwörter:
${PASSWORD_FILE}

Übersicht:
${OVERVIEW_FILE}

Die verwalteten Weboberflächen nutzen – soweit sinnvoll – HTTPS. HTTP wird auf HTTPS umgeleitet; native Standardports bleiben bei Proxmox/PBS/HA/NPM/Pangolin erhalten."
fi