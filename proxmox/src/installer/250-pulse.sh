pulse_detect_pve_host_ip() {
    local ip=""

    ip="$(
        ip -4 route get "${GATEWAY:-1.1.1.1}" 2>/dev/null |
        awk '{
            for (i=1; i<=NF; i++) {
                if ($i == "src" && (i+1) <= NF) {
                    print $(i+1)
                    exit
                }
            }
        }'
    )"

    if [[ -z "$ip" && -n "${BRIDGE:-}" ]]; then
        ip="$(
            ip -4 -o addr show dev "$BRIDGE" scope global 2>/dev/null |
            awk '{print $4}' |
            cut -d/ -f1 |
            head -n 1
        )"
    fi

    if [[ -z "$ip" ]]; then
        ip="$(
            hostname -I 2>/dev/null |
            tr ' ' '\n' |
            grep -E '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' |
            head -n 1 || true
        )"
    fi

    [[ -n "$ip" ]] || return 1
    printf '%s\n' "$ip"
}

configure_pulse_headless() {
    local ctid="$1"
    local pulse_ip="$2"
    local admin_user="$3"
    local admin_pass="$4"
    local api_token="$5"
    local discovery_subnet="$6"

    info "Pulse: Security-/Admin-Konfiguration für aktuelle v6-LXC-Installation vorbereiten."

    pct exec "$ctid" -- bash -s -- \
        "$pulse_ip" \
        "$admin_user" \
        "$admin_pass" \
        "$api_token" \
        "$discovery_subnet" "$(pve_host_timezone)" <<'EOS'
#@embed installer/payloads/250-pulse-headless-setup.sh
EOS

    ok "Pulse: Security-Konfiguration ist beschreibbar; Admin-Login wurde geprüft."
}

pulse_validate_api_token_v86() {
    local code=""

    # /api/health ist öffentlich und kann einen falschen Token nicht erkennen.
    # /api/state/summary benötigt monitoring:read und eignet sich zur echten Prüfung.
    code="$(
        curl -sS \
            --connect-timeout 5 \
            --max-time 12 \
            -o /dev/null \
            -w '%{http_code}' \
            -H "X-API-Token: ${PULSE_API_TOKEN}" \
            "http://${PULSE_IP}:7655/api/state/summary" \
            2>/dev/null || true
    )"

    case "$code" in
        2??)
            PULSE_API_TOKEN_VALID=1
            ok "Pulse API-Token wurde an einem geschützten Endpoint verifiziert."
            return 0
            ;;
        *)
            PULSE_API_TOKEN_VALID=0
            warn "Pulse API-Token ist noch nicht nutzbar (HTTP ${code:-kein Code})."
            warn "Pulse selbst ist installiert; automatische PVE/PBS-Registrierung wird übersprungen."
            return 1
            ;;
    esac
}


pulse_setup_artifact() {
    local type="$1"
    local host_url="$2"
    local backup_perms="${3:-false}"
    local response=""
    local payload=""

    payload="$(
        python3 - \
            "$type" \
            "$host_url" \
            "$backup_perms" <<'PY'
import json
import sys

node_type = sys.argv[1]
host = sys.argv[2]
backup = sys.argv[3].lower() == "true"

data = {
    "type": node_type,
    "host": host,
}

if node_type == "pve":
    data["backupPerms"] = backup

print(json.dumps(data, separators=(",", ":")))
PY
    )"

    response="$(
        curl -fsS \
            --connect-timeout 10 \
            --max-time 30 \
            -H "X-API-Token: ${PULSE_API_TOKEN}" \
            -H "Content-Type: application/json" \
            -X POST \
            --data "$payload" \
            "http://${PULSE_IP}:7655/api/setup-script-url"
    )"

    # V184: Antwort per Umgebungsvariable übergeben. Vorher konkurrierten
    # Heredoc und Here-String um stdin; Python führte dadurch die JSON-Antwort
    # als Code aus statt dieses Prüfskripts (ShellCheck SC2261).
    PULSE_SETUP_RESPONSE="$response" python3 - <<'PY'
import json
import os
from urllib.parse import urlparse

data = json.loads(os.environ["PULSE_SETUP_RESPONSE"])

token = data.get("setupToken")
url = data.get("downloadURL")
expires = data.get("expires")

if not isinstance(token, str) or not token:
    raise SystemExit("Pulse setupToken fehlt.")

if not isinstance(url, str) or not url:
    raise SystemExit("Pulse downloadURL fehlt.")

if not expires:
    raise SystemExit("Pulse setupToken-Ablaufzeit fehlt.")

parsed = urlparse(url)

if parsed.scheme not in ("http", "https"):
    raise SystemExit("Pulse downloadURL hat ein ungültiges Schema.")

print(token)
print(url)
PY
}

pulse_register_pve_host() {
    local pve_ip=""
    local artifact=""
    local setup_token=""
    local download_url=""
    local tmp=""

    pve_ip="$(pulse_detect_pve_host_ip)" || {
        warn "Pulse: Proxmox-Host-IP konnte nicht automatisch ermittelt werden."
        return 1
    }

    info "Pulse: Proxmox VE ${pve_ip} automatisch registrieren."

    artifact="$(
        pulse_setup_artifact \
            "pve" \
            "https://${pve_ip}:8006" \
            "true"
    )" || {
        warn "Pulse: Setup-Artefakt für Proxmox VE konnte nicht erzeugt werden."
        return 1
    }

    setup_token="$(sed -n '1p' <<<"$artifact")"
    download_url="$(sed -n '2p' <<<"$artifact")"

    case "$download_url" in
        "http://${PULSE_IP}/"*|"http://${PULSE_IP}:7655/"*|"https://${PULSE_IP}/"*)
            ;;
        *)
            warn "Pulse: unerwartete Setup-URL; automatische PVE-Registrierung wird aus Sicherheitsgründen nicht ausgeführt."
            return 1
            ;;
    esac

    tmp="$(mktemp /tmp/pulse-pve-setup.XXXXXX.sh)"

    if ! curl -fsSL \
        --connect-timeout 10 \
        --max-time 60 \
        "$download_url" \
        -o "$tmp"; then
        rm -f "$tmp"
        warn "Pulse: PVE-Setup-Script konnte nicht geladen werden."
        return 1
    fi

    chmod 700 "$tmp"

    if PULSE_SETUP_TOKEN="$setup_token" bash "$tmp"; then
        PULSE_PVE_REGISTERED=1
        ok "Pulse: Proxmox VE wurde automatisch registriert."
    else
        warn "Pulse: automatische Proxmox-Registrierung ist fehlgeschlagen."
        rm -f "$tmp"
        return 1
    fi

    rm -f "$tmp"
}

pulse_register_pbs() {
    local artifact=""
    local setup_token=""
    local download_url=""
    local tmp=""
    local inside="/root/pulse-pbs-setup.sh"

    (( INSTALL_PBS )) || return 0
    pct status "$PBS_ID" >/dev/null 2>&1 || return 1

    info "Pulse: Proxmox Backup Server automatisch registrieren."

    artifact="$(
        pulse_setup_artifact \
            "pbs" \
            "https://${PBS_IP}:8007" \
            "false"
    )" || {
        warn "Pulse: Setup-Artefakt für PBS konnte nicht erzeugt werden."
        return 1
    }

    setup_token="$(sed -n '1p' <<<"$artifact")"
    download_url="$(sed -n '2p' <<<"$artifact")"

    case "$download_url" in
        "http://${PULSE_IP}/"*|"http://${PULSE_IP}:7655/"*|"https://${PULSE_IP}/"*)
            ;;
        *)
            warn "Pulse: unerwartete PBS-Setup-URL; automatische Registrierung wird aus Sicherheitsgründen nicht ausgeführt."
            return 1
            ;;
    esac

    tmp="$(mktemp /tmp/pulse-pbs-setup.XXXXXX.sh)"

    if ! curl -fsSL \
        --connect-timeout 10 \
        --max-time 60 \
        "$download_url" \
        -o "$tmp"; then
        rm -f "$tmp"
        warn "Pulse: PBS-Setup-Script konnte nicht geladen werden."
        return 1
    fi

    chmod 700 "$tmp"

    pct push "$PBS_ID" "$tmp" "$inside" -perms 0700 >/dev/null
    rm -f "$tmp"

    if pct exec "$PBS_ID" -- \
        env "PULSE_SETUP_TOKEN=${setup_token}" \
        bash "$inside"; then

        PULSE_PBS_REGISTERED=1
        ok "Pulse: PBS wurde automatisch registriert."
    else
        warn "Pulse: automatische PBS-Registrierung ist fehlgeschlagen."
        pct exec "$PBS_ID" -- rm -f "$inside" >/dev/null 2>&1 || true
        return 1
    fi

    pct exec "$PBS_ID" -- rm -f "$inside" >/dev/null 2>&1 || true
}

install_pulse_community() {
    header "PULSE INSTALLIEREN & EINRICHTEN"

    install_community_generated_lxc \
        "Pulse" \
        "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/pulse.sh" \
        "$PULSE_ID" "pulse" "$PULSE_CIDR" \
        "$PULSE_CORES" "$PULSE_MEMORY" "$PULSE_DISK" "$PULSE_ROOT_PASS"

    configure_pulse_headless \
        "$PULSE_ID" \
        "$PULSE_IP" \
        "$PULSE_ADMIN_USER" \
        "$PULSE_ADMIN_PASS" \
        "$PULSE_API_TOKEN" \
        "${NETWORK_PREFIX}.0/24"

    configure_lxc_web_port80 \
        "$PULSE_ID" \
        "Pulse" \
        "http" \
        "7655"

    # V86: API-Token nicht mehr an /api/health prüfen, da Health öffentlich ist.
    if pulse_validate_api_token_v86; then
        # Standardmäßig API-only anbinden: kleinste benötigte Rechte,
        # kein zusätzlicher Agent auf dem Proxmox-Host.
        if ! pulse_register_pve_host; then
            (( OPTIMAL_INSTALL )) && die "Pulse: Proxmox-Registrierung im Optimalmodus fehlgeschlagen."
        fi

        if (( INSTALL_PBS )); then
            if ! pulse_register_pbs; then
                (( OPTIMAL_INSTALL )) && die "Pulse: PBS-Registrierung im Optimalmodus fehlgeschlagen."
            fi
        fi
    else
        (( OPTIMAL_INSTALL )) && die "Pulse: API-Token konnte im Optimalmodus nicht verifiziert werden."
    fi

    # Status für den Pulse-Fehlerwrapper außerhalb des Subshells persistieren.
    if [[ -n "${PULSE_STATE_FILE_V86:-}" ]]; then
        {
            printf 'PULSE_PVE_REGISTERED=%q\n' "$PULSE_PVE_REGISTERED"
            printf 'PULSE_PBS_REGISTERED=%q\n' "$PULSE_PBS_REGISTERED"
            printf 'PULSE_API_TOKEN_VALID=%q\n' "$PULSE_API_TOKEN_VALID"
        } > "$PULSE_STATE_FILE_V86"
        chmod 600 "$PULSE_STATE_FILE_V86"
    fi

    ok "Pulse installiert und vorkonfiguriert."
    echo "Web: https://${PULSE_IP}/"
    echo "Admin: ${PULSE_ADMIN_USER}"
    echo "API-Token gültig: $([[ "$PULSE_API_TOKEN_VALID" -eq 1 ]] && echo ja || echo nein)"
    echo "Proxmox automatisch registriert: $([[ "$PULSE_PVE_REGISTERED" -eq 1 ]] && echo ja || echo nein)"
    if (( INSTALL_PBS )); then
        echo "PBS automatisch registriert: $([[ "$PULSE_PBS_REGISTERED" -eq 1 ]] && echo ja || echo nein)"
    fi
}

run_pulse_install_step_v86() {
    local state="/tmp/pulse-install-state-v86.$$"
    local rc=0

    ui_progress_step "Pulse"

    rm -f "$state"

    # Pulse ist eine optionale Community-Erweiterung. Ein Fehler dort darf
    # Prometheus/Grafana/EMQX und den Abschluss des Master-Installers nicht stoppen.
    set +e
    (
        export PULSE_STATE_FILE_V86="$state"
        install_pulse_community
    )
    rc=$?
    set -e

    if [[ -f "$state" ]]; then
        # Nur drei numerische, vom eigenen Installer erzeugte Variablen laden.
        # shellcheck disable=SC1090
        source "$state"
        rm -f "$state"
    fi

    if (( rc != 0 )); then
        PULSE_INSTALL_FAILED=1
        PULSE_INSTALL_ERROR="Pulse-Setup fehlgeschlagen (Exit ${rc})"

        echo
        warn "Pulse-Einrichtung ist fehlgeschlagen (Exit ${rc})."
        if (( OPTIMAL_INSTALL )); then
            die "Pulse ist Bestandteil des festen Optimal-Stacks; Installation wird nicht als erfolgreich fortgesetzt."
        fi
        warn "Der übrige manuelle Installationslauf wird trotzdem fortgesetzt."
        warn "Pulse später reparieren mit: pulse-security-repair-v87"
        echo
        persist_install_secrets_v107 || true

        return 0
    fi

    PULSE_INSTALL_FAILED=0
    PULSE_INSTALL_ERROR=""
    persist_install_secrets_v107 || true
    return 0
}


install_pulse_repair_tool_v87() {
    local tool="/usr/local/sbin/pulse-security-repair-v87"

    cat > "$tool" <<'__PULSE_SECURITY_REPAIR_V87__'
#@embed installer/payloads/250-pulse-repair-tool.sh
__PULSE_SECURITY_REPAIR_V87__

    chmod 700 "$tool"
    chown root:root "$tool"
}

install_pulse_repair_tool_v87


