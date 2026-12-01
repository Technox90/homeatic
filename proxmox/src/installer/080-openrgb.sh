# =============================================================================
# V74 · OPENRGB HOST-STEUERUNG
# =============================================================================
#
# OpenRGB läuft bewusst direkt auf dem Proxmox-Host, weil Mainboard/RAM/USB-
# RGB physische Host-Hardware sind. Der SDK-Server bindet ausschließlich an
# 127.0.0.1:6742 und wird NICHT ins LAN freigegeben.
#
# Die optionale Statusanzeige nutzt OpenRGB nur als Ausgabegerät:
#   - Kritischer Fehler -> Rot
#   - Warnung           -> Orange/Rot
#   - normale CPU-Last  -> Grün / Gelb / Orange
#
# OpenRGB selbst ist kein Proxmox-Fehlermonitor. Die Fehler-/Lastlogik kommt
# daher aus dem von V74 installierten Statusdienst.
# =============================================================================

install_openrgb_manager_v74() {
    local manager="/usr/local/sbin/proxmox-openrgb"

    mkdir -p \
        /usr/local/sbin \
        /usr/local/lib \
        /home/backups \
        /home/diagnose

    cat > "$manager" <<'__OPENRGB_MANAGER_V74__'
#@embed installer/payloads/080-openrgb-manager.sh
__OPENRGB_MANAGER_V74__

    chmod 755 "$manager"
    chown root:root "$manager"

    ok "OpenRGB-Steuermenü bereit: $manager"
}

openrgb_menu_v74() {
    header "OPENRGB · MAINBOARD / RAM RGB"

    echo "OpenRGB wird direkt auf dem Proxmox-Host betrieben."
    echo
    echo "Damit kannst du unterstützte RGB-Hardware:"
    echo "  - erkennen"
    echo "  - ausschalten"
    echo "  - statisch einfärben"
    echo "  - beim Booten automatisch setzen"
    echo "  - als Proxmox Fehler-/Auslastungsanzeige verwenden"
    echo
    echo "Der OpenRGB-SDK-Server wird aus Sicherheitsgründen nur an"
    echo "127.0.0.1:6742 gebunden und nicht ins LAN freigegeben."
    echo

    install_openrgb_manager_v74

    /usr/local/sbin/proxmox-openrgb
}


resolve_guest_id() {
    if [[ "${1:-}" == "100" ]]; then
        die "VM-/CT-ID 100 ist reserviert und wird nicht vergeben. Bitte ID 101 oder höher verwenden."
    fi

    local requested="$1"
    local label="$2"
    local id="$requested"

    while true; do
        if free_id_check "$id"; then
            RESOLVED_ID="$id"
            return 0
        fi

        local kind name choice new_id
        kind="$(guest_kind "$id")"
        name="$(guest_name "$id")"

        echo
        echo "${YELLOW}ID-Konflikt:${RESET} $label möchte ID $id verwenden."
        echo "Belegt durch: $kind $id${name:+ ($name)}"
        echo
        echo "  1) Vorhandenes Objekt vollständig löschen und ID $id verwenden"
        echo "  2) Automatisch nächste freie ID verwenden"
        echo "  3) Andere ID eingeben"
        echo "  4) Installation abbrechen"
        echo

        read -rp "Auswahl [2]: " choice
        choice="${choice:-2}"

        case "$choice" in
            1)
                local confirm
                read -rp "Zur Bestätigung exakt die ID '$id' eingeben: " confirm
                if [[ "$confirm" == "$id" ]]; then
                    destroy_guest "$id"
                    RESOLVED_ID="$id"
                    return 0
                fi
                warn "Nicht gelöscht."
                ;;
            2)
                allocate_id
                RESOLVED_ID="$ALLOCATED_ID"
                ok "$label verwendet stattdessen freie ID $RESOLVED_ID."
                return 0
                ;;
            3)
                read -rp "Neue gewünschte ID: " new_id
                [[ "$new_id" =~ ^[0-9]+$ ]] || {
                    warn "Ungültige ID."
                    continue
                }
                id="$new_id"
                ;;
            4)
                die "Installation auf Wunsch abgebrochen."
                ;;
            *)
                warn "Ungültige Auswahl."
                ;;
        esac
    done
}

