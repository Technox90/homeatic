#!/usr/bin/env bash
set -Eeuo pipefail

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Installations-Passwörter dürfen nur als root angezeigt werden."
    exit 1
}

PW_DIR="/root/passwort"
LEGACY_PW_DIR="/root"

load_files() {
    mapfile -t PW_FILES < <(
        {
            find "$PW_DIR" \
                -maxdepth 1 \
                -type f \
                \( -name '*-pw-*.txt' -o -name 'install-index-*.txt' \) \
                -printf '%T@|%p\n' 2>/dev/null
            find "$LEGACY_PW_DIR" \
                -maxdepth 1 \
                -type f \
                -name 'pw-*.txt' \
                -printf '%T@|%p\n' 2>/dev/null
        } |
        sort -t'|' -k1,1nr |
        cut -d'|' -f2-
    )
}

file_label() {
    local file="$1"
    local date_text

    date_text="$(stat -c '%y' "$file" 2>/dev/null | cut -d'.' -f1)"

    printf '%s  [%s]' \
        "$(basename "$file")" \
        "${date_text:-unbekannt}"
}

confirm_secret_display() {
    local confirm

    echo
    echo "ACHTUNG: Die nächste Ausgabe enthält Klartext-Passwörter."
    read -rsp "Zum Anzeigen exakt ANZEIGEN eingeben: " confirm
    echo

    [[ "$confirm" == "ANZEIGEN" ]]
}

show_file() {
    local file="$1"

    [[ -f "$file" ]] || {
        echo "Datei nicht gefunden: $file"
        return 1
    }

    confirm_secret_display || {
        echo "Anzeige abgebrochen."
        return 0
    }

    clear 2>/dev/null || true

    echo "============================================================"
    echo " INSTALLATIONS-PASSWÖRTER"
    echo "============================================================"
    echo
    echo "Datei:"
    echo "  $file"
    echo
    echo "------------------------------------------------------------"
    cat "$file"
    echo "------------------------------------------------------------"
    echo
    echo "Es wurde KEIN zusätzliches Passwort-Log erzeugt."
}

show_latest() {
    load_files

    if (( ${#PW_FILES[@]} == 0 )); then
        echo "Keine Passwortdateien unter /root/passwort oder alte /root/pw-*.txt gefunden."
        return 1
    fi

    show_file "${PW_FILES[0]}"
}

choose_file() {
    load_files

    if (( ${#PW_FILES[@]} == 0 )); then
        echo "Keine Passwortdateien gefunden."
        return 1
    fi

    echo
    echo "Passwortdateien – neueste zuerst:"
    echo

    local i

    for i in "${!PW_FILES[@]}"; do
        printf ' %2d) %s\n' \
            "$((i + 1))" \
            "$(file_label "${PW_FILES[$i]}")"
    done

    echo
    echo "  0) Abbrechen"
    echo

    local choice
    read -rp "Datei auswählen: " choice

    [[ "$choice" =~ ^[0-9]+$ ]] || {
        echo "Ungültige Auswahl."
        return 1
    }

    (( choice == 0 )) && return 0

    if (( choice < 1 || choice > ${#PW_FILES[@]} )); then
        echo "Ungültige Auswahl."
        return 1
    fi

    show_file "${PW_FILES[$((choice - 1))]}"
}

search_files() {
    load_files

    if (( ${#PW_FILES[@]} == 0 )); then
        echo "Keine Passwortdateien gefunden."
        return 1
    fi

    local term
    echo
    read -rp "Dienst/Suchbegriff, z. B. Pi-hole, Paperless, Vaultwarden: " term

    [[ -n "$term" ]] || {
        echo "Kein Suchbegriff eingegeben."
        return 1
    }

    local matches=()
    local file

    for file in "${PW_FILES[@]}"; do
        grep -qiF -- "$term" "$file" && matches+=("$file")
    done

    if (( ${#matches[@]} == 0 )); then
        echo "Keine Passwortdatei mit '$term' gefunden."
        return 0
    fi

    echo
    echo "Treffer für '$term' – neueste zuerst:"
    echo

    local i

    for i in "${!matches[@]}"; do
        printf ' %2d) %s\n' \
            "$((i + 1))" \
            "$(file_label "${matches[$i]}")"
    done

    echo
    echo "  0) Abbrechen"
    echo

    local choice
    read -rp "Treffer auswählen [1]: " choice
    choice="${choice:-1}"

    [[ "$choice" =~ ^[0-9]+$ ]] || {
        echo "Ungültige Auswahl."
        return 1
    }

    (( choice == 0 )) && return 0

    if (( choice < 1 || choice > ${#matches[@]} )); then
        echo "Ungültige Auswahl."
        return 1
    fi

    show_file "${matches[$((choice - 1))]}"
}

list_files() {
    load_files

    if (( ${#PW_FILES[@]} == 0 )); then
        echo "Keine Passwortdateien gefunden."
        return 0
    fi

    echo
    echo "Vorhandene Installations-Passwortdateien:"
    echo

    local i

    for i in "${!PW_FILES[@]}"; do
        printf ' %2d) %s\n' \
            "$((i + 1))" \
            "$(file_label "${PW_FILES[$i]}")"
    done
}

MODE="${1:-}"

case "$MODE" in
    latest)
        show_latest
        exit $?
        ;;
    list)
        list_files
        exit $?
        ;;
    search)
        search_files
        exit $?
        ;;
esac

while true; do
    clear 2>/dev/null || true

    echo "============================================================"
    echo " INSTALLATIONS-PASSWÖRTER ABRUFEN"
    echo "============================================================"
    echo
    echo "1) Letzte Passwortdatei anzeigen"
    echo "2) Passwortdatei auswählen"
    echo "3) Nach Dienst / Namen suchen"
    echo "4) Nur Passwortdateien auflisten"
    echo "0) Beenden"
    echo

    read -rp "Auswahl [1]: " choice
    choice="${choice:-1}"

    case "$choice" in
        1)
            show_latest
            read -rp "ENTER zum Fortfahren ..." _
            ;;
        2)
            choose_file
            read -rp "ENTER zum Fortfahren ..." _
            ;;
        3)
            search_files
            read -rp "ENTER zum Fortfahren ..." _
            ;;
        4)
            list_files
            read -rp "ENTER zum Fortfahren ..." _
            ;;
        0)
            exit 0
            ;;
        *)
            echo "Ungültige Auswahl."
            sleep 1
            ;;
    esac
done

