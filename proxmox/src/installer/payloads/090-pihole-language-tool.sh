#!/usr/bin/env bash
set -Eeuo pipefail

TRANSLATE_URL="https://raw.githubusercontent.com/pimanDE/translate2german/master/translate2german.sh"
CACHE_DIR="/home/downloads/pihole-language"
SOURCE_FILE="${CACHE_DIR}/translate2german.sh"
CONVERTED_FILE="${CACHE_DIR}/translate2german.docker.sh"

LOG_DIR="/home/diagnose/pihole-language"
install -d -m 0700 -o root -g root "$LOG_DIR"

STAMP="$(date +%Y-%m-%d-%H-%M-%S)"
LOGFILE="$(mktemp "$LOG_DIR/pihole-language-${STAMP}-XXXX.log")"
chmod 600 "$LOGFILE"

# Diagnose-Logs bleiben 60 Tage erhalten; aktive Secrets liegen weiterhin
# ausschließlich unter /root/passwort.
find "$LOG_DIR" -maxdepth 1 -type f -name 'pihole-language-*.log' -mtime +60 -delete 2>/dev/null || true

exec > >(tee -a "$LOGFILE") 2>&1

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root auf dem Proxmox-Host ausführen."
    exit 1
}

find_pihole_ct() {
    local id host
    while read -r id; do
        [[ "$id" =~ ^[0-9]+$ ]] || continue
        host="$(
            pct config "$id" 2>/dev/null |
            awk -F': ' '/^hostname:/ {print $2; exit}'
        )"
        if [[ "$host" == "pihole" ]]; then
            echo "$id"
            return 0
        fi
    done < <(pct list 2>/dev/null | awk 'NR>1 {print $1}')
    return 1
}

get_ct_ip() {
    local ctid="$1"
    pct config "$ctid" 2>/dev/null |
    awk -F'ip=' '/^net0:/ {
        split($2,a,",");
        split(a[1],b,"/");
        print b[1];
        exit
    }'
}

ensure_running() {
    local ctid="$1"

    if ! pct status "$ctid" 2>/dev/null | grep -q 'status: running'; then
        echo "Starte Pi-hole-LXC CT $ctid ..."
        pct start "$ctid"
        sleep 5
    fi

    if ! pct exec "$ctid" -- docker inspect pihole >/dev/null 2>&1; then
        echo "FEHLER: Docker-Container 'pihole' wurde nicht gefunden."
        exit 1
    fi

    if [[ "$(
        pct exec "$ctid" -- docker inspect -f '{{.State.Running}}' pihole 2>/dev/null
    )" != "true" ]]; then
        echo "Starte Docker-Container pihole ..."
        pct exec "$ctid" -- docker start pihole >/dev/null
        sleep 4
    fi
}

wait_for_pihole() {
    local ctid="$1"
    local tries="${2:-60}"

    for _ in $(seq 1 "$tries"); do
        if pct exec "$ctid" -- \
            docker exec pihole sh -c \
            'wget -q -T 3 -O /dev/null http://127.0.0.1/admin/ 2>/dev/null || curl -fsS --max-time 3 http://127.0.0.1/admin/ >/dev/null 2>&1' \
            >/dev/null 2>&1; then
            return 0
        fi
        sleep 2
    done

    return 1
}

clean_english_container() {
    local ctid="$1"

    echo
    echo "Erstelle Pi-hole aus dem bereits vorhandenen Docker-Image sauber neu ..."
    echo "Die persistente Pi-hole-Konfiguration unter /etc/pihole bleibt erhalten."

    pct exec "$ctid" -- bash -lc '
        set -Eeuo pipefail
        cd /opt/pihole
        docker compose up -d --force-recreate --no-deps pihole
    '

    if wait_for_pihole "$ctid" 60; then
        echo "[OK] Pi-hole ist wieder erreichbar."
    else
        echo "WARNUNG: Pi-hole Weboberfläche antwortet noch nicht."
    fi
}

update_source() {
    mkdir -p "$CACHE_DIR"
    chmod 755 "$CACHE_DIR"

    local tmp="${SOURCE_FILE}.part"

    echo "Lade aktuelle translate2german-Quelle ..."
    echo "  $TRANSLATE_URL"

    if curl -fL --retry 3 --connect-timeout 10 \
        "$TRANSLATE_URL" \
        -o "$tmp"; then
        mv -f "$tmp" "$SOURCE_FILE"
        chmod 644 "$SOURCE_FILE"
        echo "[OK] Quelle gespeichert:"
        echo "  $SOURCE_FILE"
    else
        rm -f "$tmp"
        if [[ -s "$SOURCE_FILE" ]]; then
            echo "WARNUNG: Download fehlgeschlagen."
            echo "Verwende vorhandenen Cache:"
            echo "  $SOURCE_FILE"
        else
            echo "FEHLER: Keine Übersetzungsquelle verfügbar."
            exit 1
        fi
    fi
}

ensure_source() {
    mkdir -p "$CACHE_DIR"
    chmod 755 "$CACHE_DIR"

    if [[ -s "$SOURCE_FILE" ]]; then
        local tmp="${SOURCE_FILE}.part"

        echo "Prüfe translate2german auf Aktualität ..."
        rm -f "$tmp"

        if curl -fL --retry 3 --connect-timeout 10 \
            -R -z "$SOURCE_FILE" \
            "$TRANSLATE_URL" \
            -o "$tmp"; then
            if [[ -s "$tmp" ]]; then
                mv -f "$tmp" "$SOURCE_FILE"
                chmod 644 "$SOURCE_FILE"
                echo "[OK] Übersetzungsquelle aktualisiert."
            else
                rm -f "$tmp"
                echo "[OK] Übersetzungsquelle bereits aktuell."
            fi
        else
            rm -f "$tmp"
            echo "WARNUNG: Online-Prüfung fehlgeschlagen – vorhandener Cache wird benutzt."
        fi
    else
        update_source
    fi
}

convert_for_docker() {
    python3 - "$SOURCE_FILE" "$CONVERTED_FILE" <<'PY'
import re
import shlex
import sys

src_path = sys.argv[1]
dst_path = sys.argv[2]

dep_block_start = re.compile(r"^\s*if\s+dpkg-query\s+-s\s+rpl\b")
sudo_prefix = re.compile(r"^(\s*)sudo\s+")
rpl_active = re.compile(r"^\s*rpl\s+--encoding\s+UTF-8\b")

in_dep_block = False
dep_if_depth = 0
converted_count = 0
unconverted_lines = []

def sed_escape(value: str) -> str:
    return value.replace("\\", "\\\\").replace("&", r"\&").replace("|", r"\|")

def shell_single_quote(value: str) -> str:
    return "'" + value.replace("'", "'\"'\"'") + "'"

with open(src_path, "r", encoding="utf-8") as fin, \
     open(dst_path, "w", encoding="utf-8") as fout:

    for lineno, raw_line in enumerate(fin, start=1):
        line = raw_line.rstrip("\n")

        if dep_block_start.match(line):
            in_dep_block = True
            dep_if_depth = 1
            continue

        if in_dep_block:
            stripped = line.strip()
            if stripped.startswith("if "):
                dep_if_depth += 1
            if stripped == "fi":
                dep_if_depth -= 1
                if dep_if_depth == 0:
                    in_dep_block = False
            continue

        no_sudo = sudo_prefix.sub(r"\1", line, count=1)
        no_sudo = re.sub(r"\bhostname\s+-I\b", "hostname -i", no_sudo)
        stripped = no_sudo.strip()

        if stripped == "clear":
            fout.write(": # clear im Docker-Lauf übersprungen\n")
            continue

        if stripped.startswith("#") or stripped == "":
            fout.write(no_sudo + "\n")
            continue

        try:
            parts = shlex.split(no_sudo, posix=True)
        except ValueError:
            fout.write(no_sudo + "\n")
            continue

        if (
            len(parts) >= 6
            and parts[0] == "rpl"
            and parts[1] == "--encoding"
            and parts[2] == "UTF-8"
        ):
            src = parts[3]
            dst = parts[4]
            file_path = " ".join(parts[5:])
            sed_expr = "s|{}|{}|g".format(
                sed_escape(src),
                sed_escape(dst),
            )
            fout.write(
                "sed -i {} {}\n".format(
                    shell_single_quote(sed_expr),
                    shell_single_quote(file_path),
                )
            )
            converted_count += 1
            continue

        fout.write(no_sudo + "\n")

with open(dst_path, "r", encoding="utf-8") as chk:
    for lineno, raw_line in enumerate(chk, start=1):
        if raw_line.lstrip().startswith("#"):
            continue
        if rpl_active.search(raw_line):
            unconverted_lines.append(lineno)

if unconverted_lines:
    print(
        "FEHLER: Unkonvertierte rpl-Zeilen: {}".format(
            ",".join(map(str, unconverted_lines))
        ),
        file=sys.stderr,
    )
    raise SystemExit(2)

if converted_count == 0:
    print(
        "FEHLER: Keine rpl-Befehle gefunden. Upstream-Format evtl. geändert.",
        file=sys.stderr,
    )
    raise SystemExit(3)

print(f"Konvertierte Übersetzungsbefehle: {converted_count}")
PY

    chmod 700 "$CONVERTED_FILE"
}

show_versions() {
    local ctid="$1"
    echo
    echo "Installierte Pi-hole-Versionen:"
    pct exec "$ctid" -- docker exec pihole pihole -v 2>/dev/null || true
    echo
    echo "Hinweis:"
    echo "  translate2german ist eine Community-Übersetzung."
    echo "  Der aktuelle Repository-Stand nennt Pi-hole Web v6.6 als Zielversion."
}

apply_de() {
    local ctid="$1"

    show_versions "$ctid"
    ensure_source
    convert_for_docker

    clean_english_container "$ctid"

    echo
    echo "Übertrage Docker-kompatible Übersetzung in den LXC ..."
    pct exec "$ctid" -- mkdir -p /opt/pihole/language-cache
    pct push \
        "$ctid" \
        "$CONVERTED_FILE" \
        /opt/pihole/language-cache/translate2german.docker.sh

    echo "Wende deutsche Übersetzung an ..."

    pct exec "$ctid" -- bash -lc '
        set -Eeuo pipefail
        docker exec -i pihole sh -s \
            < /opt/pihole/language-cache/translate2german.docker.sh
    '

    echo
    echo "Prüfe Übersetzung ..."

    if pct exec "$ctid" -- docker exec pihole \
        grep -Fq 'Ups! Zugriff verweigert.' \
        /var/www/html/admin/error403.lp 2>/dev/null; then

        pct exec "$ctid" -- docker exec pihole \
            sh -c 'printf "DE\n" > /var/www/html/.pihole-language'

        pct exec "$ctid" -- \
            sh -c 'printf "DE\n" > /opt/pihole/.web-language'

        echo "[OK] Deutsche Pi-hole-Weboberfläche aktiviert."
    else
        echo
        echo "FEHLER: Die deutsche Übersetzung konnte nicht verifiziert werden."
        echo "Möglicherweise passt die aktuelle Pi-hole-Webversion nicht"
        echo "zum derzeitigen translate2german-Stand."
        echo
        echo "Übersetzungsfehler aus dem Docker-Container:"
        pct exec "$ctid" -- docker exec pihole \
            sh -c 'cat /tmp/error-translate.log 2>/dev/null || true' || true
        exit 1
    fi
}

apply_en() {
    local ctid="$1"
    clean_english_container "$ctid"
    pct exec "$ctid" -- \
        sh -c 'printf "EN\n" > /opt/pihole/.web-language'
    echo "[OK] Englische Original-Weboberfläche aktiviert."
}

show_status() {
    local ctid="$1"
    local configured="unbekannt"
    local runtime="EN"

    configured="$(
        pct exec "$ctid" -- \
            sh -c 'cat /opt/pihole/.web-language 2>/dev/null || true' |
        tr -d '\r\n'
    )"

    if pct exec "$ctid" -- docker exec pihole \
        test -f /var/www/html/.pihole-language \
        >/dev/null 2>&1; then
        runtime="DE"
    fi

    echo "Gespeicherter Sprachmodus:"
    echo "  ${configured:-unbekannt}"
    echo
    echo "Aktuell im Docker-Container erkannt:"
    echo "  $runtime"

    if [[ "$configured" == "DE" && "$runtime" != "DE" ]]; then
        echo
        echo "WARNUNG:"
        echo "  DE ist gespeichert, die Übersetzung ist im aktuellen Container"
        echo "  aber nicht mehr vorhanden. Das kann nach einem Docker-Update passieren."
        echo "  Erneut anwenden: pihole-language DE"
    fi
}

usage() {
    cat <<'EOF'
Verwendung:
  pihole-language
  pihole-language DE
  pihole-language EN
  pihole-language status
  pihole-language update
EOF
}

CTID="$(find_pihole_ct || true)"

if [[ -z "$CTID" ]]; then
    echo "FEHLER: Kein LXC mit hostname 'pihole' gefunden."
    exit 1
fi

ensure_running "$CTID"
PIHOLE_IP="$(get_ct_ip "$CTID")"

MODE="${1:-}"
MODE="${MODE^^}"

if [[ -z "$MODE" ]]; then
    clear 2>/dev/null || true

    echo "============================================================"
    echo " PI-HOLE SPRACHE"
    echo "============================================================"
    echo
    echo "CT-ID: $CTID"
    echo "IP:    ${PIHOLE_IP:-unbekannt}"
    echo
    echo "1) Deutsch (translate2german)"
    echo "2) Englisch (Pi-hole Original)"
    echo "3) Status"
    echo "4) Übersetzungsquelle aktualisieren"
    echo "0) Abbrechen"
    echo

    read -rp "Auswahl [3]: " CHOICE
    CHOICE="${CHOICE:-3}"

    case "$CHOICE" in
        1) MODE="DE" ;;
        2) MODE="EN" ;;
        3) MODE="STATUS" ;;
        4) MODE="UPDATE" ;;
        0) exit 0 ;;
        *) echo "Ungültige Auswahl."; exit 1 ;;
    esac
fi

case "$MODE" in
    DE) apply_de "$CTID" ;;
    EN) apply_en "$CTID" ;;
    STATUS) show_status "$CTID" ;;
    UPDATE) update_source ;;
    -H|--HELP|HELP) usage ;;
    *) usage; exit 1 ;;
esac

echo
if [[ -n "$PIHOLE_IP" ]]; then
    echo "Pi-hole:"
    echo "  http://${PIHOLE_IP}/admin/"
    echo
fi

echo "Log:"
echo "  $LOGFILE"

