# -----------------------------------------------------------------------------
# V147 · automatisches Installer-Self-Update vor jedem normalen Start
# -----------------------------------------------------------------------------
# Bei "bash proxmox.sh" wird immer der aktuelle Stand von GitHub main geprüft.
# Entscheidend ist der komplette Dateiinhalt, nicht nur die Versionsnummer.
# Ein Update wird ausschließlich übernommen, wenn Download, Marker und
# Bash-Syntaxprüfung erfolgreich sind. Danach wird die neue Version per exec
# mit denselben Argumenten gestartet. Der Guard verhindert eine Neustartschleife.
proxmox_self_update_v147() {
    # V184: Updates kommen nur noch aus dem neuesten GitHub-Release, nicht mehr
    # direkt aus main. Releases entstehen erst, nachdem beide CI-Validierungen
    # auf genau diesem Commit erfolgreich waren. Ältere oder gleiche Versionen
    # werden nie installiert (kein Downgrade).
    local self="$PROXMOX_SELF_PATH"
    local repo_url="https://github.com/Technox90/homeatic"
    local raw_base="https://raw.githubusercontent.com/Technox90/homeatic"
    local backup_dir="/home/backups/proxmox-installer-self-update"
    local tmp=""
    local stamp=""
    local backup=""
    local release_url=""
    local tag=""
    local url=""
    local local_version="unbekannt"
    local remote_version="unbekannt"
    local local_num=0
    local remote_num=0

    [[ "${PROXMOX_SELFUPDATE_DONE:-0}" == "1" ]] && return 0

    echo
    echo "============================================================"
    echo " INSTALLER-UPDATEPRÜFUNG"
    echo "============================================================"
    echo "Quelle: neuestes geprüftes Release"
    echo "  $repo_url/releases/latest"
    echo

    if [[ ! -f "$self" ]]; then
        echo "[WARNUNG] Laufende Installer-Datei ist nicht als normale Datei verfügbar."
        echo "          Self-Update wird für diesen Start übersprungen."
        return 0
    fi

    if ! command -v curl >/dev/null 2>&1; then
        echo "[WARNUNG] curl ist noch nicht verfügbar."
        echo "          Self-Update wird übersprungen; vorhandener Installer startet weiter."
        return 0
    fi

    # /releases/latest leitet auf /releases/tag/V<nummer> weiter; dafür ist
    # weder die GitHub-API (Rate-Limit) noch ein JSON-Parser nötig.
    release_url="$(
        curl --silent --show-error --head --output /dev/null \
            --retry 3 --retry-delay 2 --connect-timeout 10 --max-time 30 \
            --write-out '%{redirect_url}' \
            "$repo_url/releases/latest" 2>/dev/null || true
    )"
    tag="${release_url##*/releases/tag/}"

    if [[ "$release_url" != "$repo_url/releases/tag/"* ]] || [[ ! "$tag" =~ ^V[0-9]+$ ]]; then
        echo "[WARNUNG] Neuestes Release konnte nicht ermittelt werden."
        echo "          Vorhandener Installer startet unverändert weiter."
        return 0
    fi

    url="$raw_base/$tag/proxmox/proxmox.sh"
    echo "Release: $tag"
    echo

    tmp="$(mktemp /tmp/proxmox-proxmox-selfupdate.XXXXXX)" || {
        echo "[WARNUNG] Temporäre Update-Datei konnte nicht angelegt werden."
        return 0
    }

    if ! curl --fail --silent --show-error --location \
        --retry 3 --retry-delay 2 --connect-timeout 10 --max-time 90 \
        "$url" -o "$tmp"
    then
        echo "[WARNUNG] GitHub ist nicht erreichbar oder der Download ist fehlgeschlagen."
        echo "          Vorhandener Installer startet unverändert weiter."
        rm -f -- "$tmp"
        return 0
    fi

    if [[ ! -s "$tmp" ]] ||
       ! head -n1 "$tmp" | grep -qx '#!/usr/bin/env bash' ||
       ! grep -qx "# PROXMOX MODULARER KOMPLETT-INSTALLER $tag" "$tmp"
    then
        echo "[WARNUNG] Release-Datei ist kein gültiger Proxmox-Installer $tag."
        echo "          Lokale Datei wird NICHT verändert."
        rm -f -- "$tmp"
        return 0
    fi

    if ! bash -n "$tmp"; then
        echo "[WARNUNG] Release-Version hat die Bash-Syntaxprüfung nicht bestanden."
        echo "          Lokale Datei wird NICHT verändert."
        rm -f -- "$tmp"
        return 0
    fi

    local_version="$(
        grep -m1 -oE 'KOMPLETT-INSTALLER V[0-9]+' "$self" 2>/dev/null |
        awk '{print $NF}' || true
    )"
    local_version="${local_version:-unbekannt}"
    remote_version="$tag"
    [[ "$local_version" =~ ^V([0-9]+)$ ]] && local_num="${BASH_REMATCH[1]}"
    remote_num="${tag#V}"

    if cmp -s -- "$self" "$tmp"; then
        echo "[OK] Installer ist aktuell: $local_version"
        rm -f -- "$tmp"
        return 0
    fi

    if (( 10#$remote_num <= 10#$local_num )); then
        if (( 10#$remote_num == 10#$local_num )); then
            echo "[OK] Installer entspricht Release $remote_version (lokal abweichende Datei bleibt erhalten)."
        else
            echo "[OK] Lokaler Installer $local_version ist neuer als Release $remote_version."
        fi
        echo "     Kein Update, kein Downgrade."
        rm -f -- "$tmp"
        return 0
    fi

    echo "[UPDATE] Neues Release gefunden: $local_version -> $remote_version"

    if ! install -d -m 0700 -o root -g root "$backup_dir"; then
        echo "[WARNUNG] Backup-Verzeichnis konnte nicht angelegt werden."
        echo "          Update wird aus Sicherheitsgründen nicht installiert."
        rm -f -- "$tmp"
        return 0
    fi

    stamp="$(date +%Y-%m-%d-%H-%M-%S)"
    backup="$backup_dir/proxmox-${local_version}-${stamp}.sh"

    if ! install -m 0700 -o root -g root -- "$self" "$backup"; then
        echo "[WARNUNG] Bestehender Installer konnte nicht gesichert werden."
        echo "          Update wird aus Sicherheitsgründen nicht installiert."
        rm -f -- "$tmp"
        return 0
    fi

    if ! install -m 0755 -o root -g root -- "$tmp" "$self"; then
        echo "[WARNUNG] Neue Installer-Version konnte nicht installiert werden."
        echo "          Backup: $backup"
        rm -f -- "$tmp"
        return 0
    fi

    rm -f -- "$tmp"

    echo "[OK] Installer aktualisiert."
    echo "     Backup: $backup"
    echo "     Starte $remote_version jetzt neu ..."
    echo

    export PROXMOX_SELFUPDATE_DONE=1
    exec /usr/bin/env bash "$self" "$@"
}

proxmox_self_update_v147 "$@"

# V184: Fremdskripte nie mehr direkt aus einer curl-Ausgabe heraus ausführen.
# Erst vollständig herunterladen, Inhalt und Bash-Syntax prüfen, dann starten.
# Ein abgebrochener Download führt so zu einem Fehler statt zu einem leeren
# oder halben Skriptlauf. Umgebungsvariablen vor dem Aufruf werden vererbt.
run_remote_script_v184() {
    local url="$1"
    shift
    local tmp rc=0

    tmp="$(mktemp /tmp/proxmox-remote-script.XXXXXX)" || return 1

    if ! curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 10 --max-time 60 \
        "$url" -o "$tmp"
    then
        echo "[FEHLER] Skript konnte nicht geladen werden: $url" >&2
        rm -f -- "$tmp"
        return 1
    fi

    if [[ ! -s "$tmp" ]] || ! bash -n "$tmp"; then
        echo "[FEHLER] Skript ist leer oder hat ungültige Bash-Syntax: $url" >&2
        rm -f -- "$tmp"
        return 1
    fi

    bash "$tmp" "$@" || rc=$?
    rm -f -- "$tmp"
    return "$rc"
}

export DEBIAN_FRONTEND=noninteractive

