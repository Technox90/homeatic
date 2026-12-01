# -----------------------------------------------------------------------------
# Pi-hole Passwort-Reset Tool
# -----------------------------------------------------------------------------

install_pihole_password_reset_tool() {
    local tool="/usr/local/sbin/pihole-reset-password"

    cat > "$tool" <<'__PIHOLE_RESET_TOOL__'
#@embed installer/payloads/090-pihole-reset-tool.sh
__PIHOLE_RESET_TOOL__

    chmod 700 "$tool"
    chown root:root "$tool"
}


# Reset-Tool bei jedem Start des Master-Installers aktualisieren.
install_pihole_password_reset_tool

# -----------------------------------------------------------------------------
# V83 · Pi-hole Home-Assistant App-Passwort + Auth-Manager
# -----------------------------------------------------------------------------

install_pihole_auth_tools_v83() {
    local app_tool="/usr/local/sbin/pihole-ha-app-password"
    local manager="/usr/local/sbin/pihole-auth-manager"

    cat > "$app_tool" <<'__PIHOLE_HA_APP_TOOL_V83__'
#@embed installer/payloads/090-pihole-ha-app-tool.sh
__PIHOLE_HA_APP_TOOL_V83__

    chmod 700 "$app_tool"
    chown root:root "$app_tool"

    cat > "$manager" <<'__PIHOLE_AUTH_MANAGER_V83__'
#!/usr/bin/env bash
set -Eeuo pipefail

while true; do
    clear 2>/dev/null || true
    echo "============================================================"
    echo " PI-HOLE AUTHENTIFIZIERUNG"
    echo "============================================================"
    echo
    echo "1) Web/API-Passwort setzen oder ändern"
    echo "2) Home-Assistant App-Passwort erzeugen / ersetzen"
    echo "3) Home-Assistant Verbindungsdaten anzeigen"
    echo "0) Beenden"
    echo
    read -rp "Auswahl: " CHOICE

    case "$CHOICE" in
        1)
            /usr/local/sbin/pihole-reset-password
            exit $?
            ;;
        2)
            /usr/local/sbin/pihole-ha-app-password
            exit $?
            ;;
        3)
            CTID="$(
                pct list 2>/dev/null |
                awk 'NR>1 {print $1}' |
                while read -r id; do
                    host="$(pct config "$id" 2>/dev/null | awk -F": " '/^hostname:/ {print $2; exit}')"
                    [[ "$host" == "pihole" ]] && { echo "$id"; break; }
                done
            )"

            if [[ -z "$CTID" ]]; then
                echo "Pi-hole nicht gefunden."
            else
                IP="$(
                    pct config "$CTID" |
                    awk -F'ip=' '/^net0:/ {
                        split($2,a,","); split(a[1],b,"/"); print b[1]; exit
                    }'
                )"
                echo
                echo "Home Assistant:"
                echo "  Host:       $IP"
                echo "  Port:       80"
                echo "  Location:   /admin"
                echo "  SSL:        AUS"
                echo "  App-Passwort neu erzeugen: pihole-ha-app-password"
            fi
            echo
            read -rp "ENTER zum Fortfahren ..." _
            ;;
        0|"")
            exit 0
            ;;
        *)
            echo "Ungültige Auswahl."
            sleep 1
            ;;
    esac
done
__PIHOLE_AUTH_MANAGER_V83__

    chmod 700 "$manager"
    chown root:root "$manager"
}

install_pihole_auth_tools_v83

# -----------------------------------------------------------------------------
# Pi-hole Sprachumschaltung DE / EN
# -----------------------------------------------------------------------------

install_pihole_language_tool() {
    local tool="/usr/local/sbin/pihole-language"

    cat > "$tool" <<'__PIHOLE_LANGUAGE_TOOL__'
#@embed installer/payloads/090-pihole-language-tool.sh
__PIHOLE_LANGUAGE_TOOL__

    chmod 700 "$tool"
    chown root:root "$tool"
}

install_pihole_language_tool


