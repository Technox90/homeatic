# =============================================================================
# V151 · GENERISCHES DASHBOARD-BRANDING / UPDATE-SCHUTZ
# =============================================================================
#
# Grundregeln:
# - Dashboard-Updates überschreiben Logo/Favicon NIEMALS.
# - Erst-/Neuinstallationen erhalten nur neutrale transparente Platzhalter.
# - Platzhalter werden nur angelegt, wenn die Zieldatei noch nicht existiert.
# - Eigene Bilder liegen lokal als:
#     /opt/dashboard/static/assets/logo.png
#     /opt/dashboard/static/assets/favicon.png
# =============================================================================

DASHBOARD_INSTALL_NAME_V151="${DASHBOARD_INSTALL_NAME_V151:-}"
DASHBOARD_INSTALL_LOGO_TEXT_V151="${DASHBOARD_INSTALL_LOGO_TEXT_V151:-}"
DASHBOARD_INSTALL_LOGO_STYLE_V151="${DASHBOARD_INSTALL_LOGO_STYLE_V151:-}"
DASHBOARD_BRANDING_NEW_V151="${DASHBOARD_BRANDING_NEW_V151:-0}"

prepare_dashboard_branding_v151() {
    (( INSTALL_DASHBOARD )) || return 0

    local settings="/etc/pve-sensor-dashboard/ui.json"
    local index="/opt/dashboard/static/index.html"
    local current_name="PVE Hardware Monitor"
    local current_logo="PROXMOX"
    local current_style="neon"
    local values=()
    local value=""
    local style=""

    DASHBOARD_BRANDING_NEW_V151=0
    if [[ ! -f "$index" ]] ||
       (( ${RESET_DASHBOARD_DATA:-0} )) ||
       (( ${RESET_DASHBOARD_APP_ONLY:-0} )); then
        DASHBOARD_BRANDING_NEW_V151=1
    fi

    if [[ -s "$settings" ]]; then
        mapfile -t values < <(
            python3 - "$settings" <<'PYV151READ'
from pathlib import Path
import json
import sys

try:
    data = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
except Exception:
    data = {}

print(str(data.get("website_name") or "PVE Hardware Monitor"))
print(str(data.get("logo_text") or "PROXMOX"))
print(str(data.get("logo_style") or "neon"))
PYV151READ
        )

        [[ -n "${values[0]:-}" ]] && current_name="${values[0]}"
        [[ -n "${values[1]:-}" ]] && current_logo="${values[1]}"
        [[ -n "${values[2]:-}" ]] && current_style="${values[2]}"
    fi

    if (( ! DASHBOARD_BRANDING_NEW_V151 )); then
        DASHBOARD_INSTALL_NAME_V151="$current_name"
        DASHBOARD_INSTALL_LOGO_TEXT_V151="$current_logo"
        DASHBOARD_INSTALL_LOGO_STYLE_V151="$current_style"
        info "Dashboard-Update erkannt: Name, Logo und Favicon bleiben erhalten."
        return 0
    fi

    if (( ${OPTIMAL_INSTALL:-0} )); then
        DASHBOARD_INSTALL_NAME_V151="$current_name"
        DASHBOARD_INSTALL_LOGO_TEXT_V151="$current_logo"
        DASHBOARD_INSTALL_LOGO_STYLE_V151="$current_style"
        return 0
    fi

    value="$(
        tui_input \
            "DASHBOARD · NAME" \
            "Wie soll das Dashboard heißen?\n\nBeispiel: PVE Hardware Monitor" \
            "$current_name"
    )" || value="$current_name"

    value="$(printf '%s' "$value" | tr '\r\n' '  ' | sed -E 's/^[[:space:]]+|[[:space:]]+$//g')"
    [[ -n "$value" ]] || value="$current_name"
    DASHBOARD_INSTALL_NAME_V151="${value:0:80}"

    value="$(
        tui_input \
            "DASHBOARD · LOGO-TEXT" \
            "Fallback-Text im Menü, falls logo.png leer oder nicht vorhanden ist.\n\nBeispiel: PROXMOX\nMaximal 24 Zeichen." \
            "$current_logo"
    )" || value="$current_logo"

    value="$(printf '%s' "$value" | tr '\r\n' '  ' | sed -E 's/^[[:space:]]+|[[:space:]]+$//g')"
    [[ -n "$value" ]] || value="$current_logo"
    DASHBOARD_INSTALL_LOGO_TEXT_V151="${value:0:24}"

    if (( ${TUI_AVAILABLE:-0} )); then
        style="$(
            whiptail \
                --backtitle "${TUI_BACKTITLE:-Proxmox Installer}" \
                --title "DASHBOARD · FALLBACK-DESIGN" \
                --ok-button "Übernehmen" \
                --cancel-button "Standard" \
                --menu "Design für den Text-Fallback auswählen" \
                18 78 6 \
                "neon" "Neon · futuristisch" \
                "orbit" "Orbit · technisch" \
                "pulse" "Pulse · Monitoring" \
                "minimal" "Minimal · reduziert" \
                3>&1 1>&2 2>&3
        )" || style="$current_style"
    else
        read -rp "Fallback-Design [neon/orbit/pulse/minimal] [$current_style]: " style
        style="${style:-$current_style}"
    fi

    case "$style" in
        neon|orbit|pulse|minimal) ;;
        *) style="neon" ;;
    esac

    DASHBOARD_INSTALL_LOGO_STYLE_V151="$style"

    info "Dashboard-Name: ${DASHBOARD_INSTALL_NAME_V151}"
    info "Fallback-Logo-Text: ${DASHBOARD_INSTALL_LOGO_TEXT_V151}"
}

install_dashboard_branding_v154() {
    header "DASHBOARD · TOOLBAR / BRANDING"

    local ref="4d884960334c38c8e4f7ba13728fc6e1b67d7a1d"
    local index="/opt/dashboard/static/index.html"
    local asset_dir="/opt/dashboard/static/assets"
    local logo_target="${asset_dir}/logo.png"
    local favicon_target="${asset_dir}/favicon.png"
    local legacy_logo="${asset_dir}/logo-lt-wbh.png"
    local legacy_favicon="${asset_dir}/favicon-lt-wbh.png"
    local settings="/etc/pve-sensor-dashboard/ui.json"
    local helper="/usr/local/sbin/pve-dashboard-settings-helper"
    local cache="/home/downloads/proxmox/dashboard-branding/v154"
    local backup="/home/backups/pve-dashboard-branding-v154-$(date +%Y%m%d-%H%M%S)"
    local website_name="${DASHBOARD_INSTALL_NAME_V151:-PVE Hardware Monitor}"
    local logo_text="${DASHBOARD_INSTALL_LOGO_TEXT_V151:-DASHBOARD}"
    local logo_style="${DASHBOARD_INSTALL_LOGO_STYLE_V151:-neon}"

    [[ -f "$index" ]] || die "Dashboard Branding: index.html fehlt."
    [[ -f "$settings" ]] || die "Dashboard Branding: ui.json fehlt."
    [[ -x "$helper" ]] || die "Dashboard Branding: Settings-Helper fehlt."

    mkdir -p "$cache" "$backup" "$asset_dir"

    if [[ ! -e "$logo_target" && -f "$legacy_logo" ]]; then
        cp -a "$legacy_logo" "$logo_target"
        ok "Vorhandenes Logo als assets/logo.png übernommen."
    fi

    if [[ ! -e "$favicon_target" && -f "$legacy_favicon" ]]; then
        cp -a "$legacy_favicon" "$favicon_target"
        ok "Vorhandenes Favicon als assets/favicon.png übernommen."
    fi

    curl -fsSL \
        "https://raw.githubusercontent.com/Technox90/homeatic/$ref/dashboard/branding-v154.css" \
        -o "$cache/branding-v154.css"

    curl -fsSL \
        "https://raw.githubusercontent.com/Technox90/homeatic/$ref/dashboard/branding-v154.js" \
        -o "$cache/branding-v154.js"

    grep -Fq 'Dashboard Toolbar V154' "$cache/branding-v154.css" ||
        die "Branding CSS V154 ungültig."

    grep -Fq 'Dashboard Toolbar V154' "$cache/branding-v154.js" ||
        die "Branding JavaScript V154 ungültig."

    if (( DASHBOARD_BRANDING_NEW_V151 )); then
        if [[ ! -e "$logo_target" ]]; then
            curl -fsSL \
                "https://raw.githubusercontent.com/Technox90/homeatic/$ref/dashboard/assets/logo.png" \
                -o "$cache/logo.png"
            install -m 0644 -o root -g root "$cache/logo.png" "$logo_target"
            ok "Neutraler leerer Logo-Platzhalter angelegt: $logo_target"
        else
            info "Logo vorhanden und unverändert beibehalten: $logo_target"
        fi

        if [[ ! -e "$favicon_target" ]]; then
            curl -fsSL \
                "https://raw.githubusercontent.com/Technox90/homeatic/$ref/dashboard/assets/favicon.png" \
                -o "$cache/favicon.png"
            install -m 0644 -o root -g root "$cache/favicon.png" "$favicon_target"
            ok "Neutraler leerer Favicon-Platzhalter angelegt: $favicon_target"
        else
            info "Favicon vorhanden und unverändert beibehalten: $favicon_target"
        fi
    else
        info "Dashboard-Update: logo.png/favicon.png werden NICHT verändert."
    fi

    cp -a "$index" "$backup/index.html"
    cp -a "$settings" "$backup/ui.json"
    cp -a "$helper" "$backup/pve-dashboard-settings-helper"

    WEBSITE_NAME="$website_name" \
    LOGO_TEXT="$logo_text" \
    LOGO_STYLE="$logo_style" \
    python3 - "$settings" "$helper" "$index" "$cache/branding-v154.css" "$cache/branding-v154.js" <<'PYV154'
#@embed dashboard/payloads/250-branding.py
PYV154

    chown root:root "$index" "$helper"
    chmod 644 "$index"
    chmod 755 "$helper"

    chown root:pve-monitor "$settings"
    chmod 640 "$settings"

    [[ -f "$logo_target" ]] && {
        chown root:root "$logo_target"
        chmod 644 "$logo_target"
    }

    [[ -f "$favicon_target" ]] && {
        chown root:root "$favicon_target"
        chmod 644 "$favicon_target"
    }

    systemctl restart pve-sensor-web.service
    nginx -t
    systemctl reload nginx

    ok "Dashboard Toolbar/Branding aktiv: $website_name"
    info "Toolbar: links ☰+Logo · mittig LIVE/USV · rechts Neustart/Herunterfahren"
    info "Eigene Bilder: $logo_target und $favicon_target"
    info "Updates überschreiben diese beiden Dateien niemals."
}


