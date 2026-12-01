# =============================================================================
# V140 · PROXMOX DASHBOARD-MODUL
# =============================================================================
# Die komplette Dashboard-Logik liegt nicht mehr im Master-Installer.
# Sie wird über einen unveränderlichen Git-Commit in /home/downloads gecacht
# und anschließend mit source in den aktuellen Installer-Kontext eingebunden.
PROXMOX_MODULE_REF="a67fde582a949654d0f867fa386be1bb27017f3f"
PROXMOX_MODULE_RAW_BASE="https://raw.githubusercontent.com/Technox90/homeatic/${PROXMOX_MODULE_REF}/proxmox/modules"

load_proxmox_module_v140() {
    local module="$1"
    local module_dir="${PROXMOX_DOWNLOAD_DIR}/proxmox/modules/${PROXMOX_MODULE_REF}"
    local module_file="${module_dir}/${module}.sh"
    local module_url="${PROXMOX_MODULE_RAW_BASE}/${module}.sh"
    local tmp="${module_file}.tmp"

    install -d -m 0700 -o root -g root "$PROXMOX_DOWNLOAD_DIR"
    install -d -m 0755 -o root -g root "$module_dir"

    if [[ ! -s "$module_file" ]]; then
        rm -f "$tmp"
        curl --fail --silent --show-error --location \
            --retry 3 --retry-delay 2 --connect-timeout 15 \
            "$module_url" -o "$tmp" ||
            die "Proxmox-Modul konnte nicht geladen werden: $module_url"

        [[ -s "$tmp" ]] || die "Proxmox-Modul ist leer: $module_url"
        mv -f "$tmp" "$module_file"
        chmod 0644 "$module_file"
    fi

    bash -n "$module_file" ||
        die "Syntaxprüfung des Proxmox-Moduls fehlgeschlagen: $module_file"

    # shellcheck source=/dev/null
    source "$module_file"

    ok "Proxmox-Modul geladen: $module"
    info "Modul-Cache: $module_file"
}

load_proxmox_module_v140 "dashboard"

