#!/usr/bin/env bash
# =============================================================================
# PROXMOX DASHBOARD-MODUL · eingeführt V140 · aktueller Stand V164
# =============================================================================
# HINWEIS: Diese Datei wird erzeugt. Quellen: proxmox/src/dashboard/
#          Änderungen dort vornehmen, dann: python3 proxmox/build.py
# Dieses Modul wird von proxmox/proxmox.sh versionsgebunden aus GitHub geladen.
# Es enthält die vollständige Dashboard-Installations-, Patch-, Settings-,
# Kategorie-, USV-, Pi-hole- und Layout-Logik, die bis V139 direkt im
# Hauptinstaller eingebettet war.
#
# WICHTIG:
# - Das Modul wird mit "source" geladen und teilt deshalb bewusst den globalen
#   Kontext des Master-Installers (header, ok, warn, die, TLS-Helfer usw.).
# - Keine eigenen set -e/set -u Optionen hier setzen.
# =============================================================================

dashboard_link_upsert() {
    local name="$1"
    local url="$2"

    command -v pve-dashboard-link >/dev/null 2>&1 || return 0

    local tmp
    tmp="$(mktemp)"
    printf '%s|%s|new\n' "$name" "$url" > "$tmp"
    pve-dashboard-link import "$tmp" >/dev/null 2>&1 || true
    rm -f "$tmp"
}

