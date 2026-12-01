#!/usr/bin/env bash
# proxmox-backup-jetzt (V189)
# Startet sofort ein Backup (Host-Daten + Gäste) als Hintergrund-Dienst, zeigt
# den Fortschritt live und beendet sich selbst, sobald das Backup fertig ist.
#
#   proxmox-backup-jetzt              alle Gäste
#   proxmox-backup-jetzt 101 110      nur bestimmte Gäste
#
# Strg+C oder eine getrennte SSH-Verbindung beenden nur die Anzeige; das Backup
# läuft weiter. Ein erneuter Aufruf zeigt ein laufendes Backup wieder an.
set -Euo pipefail

UNIT="proxmox-backup-jetzt"
SELF="/usr/local/sbin/proxmox-backup-jetzt"
HOST_BACKUP="/usr/local/sbin/proxmox-host-backup"

# Interner Modus: läuft innerhalb des systemd-Dienstes.
if [[ "${1:-}" == "--run" ]]; then
    storage="$2"
    shift 2
    rc=0
    echo "== Host-Backup"
    if [[ -x "$HOST_BACKUP" ]]; then
        "$HOST_BACKUP" "$storage" || rc=1
    else
        echo "[INFO] proxmox-host-backup nicht installiert; übersprungen."
    fi
    echo "== Gäste-Backup"
    vzdump "$@" --storage "$storage" --mode snapshot --compress zstd || rc=1
    exit "$rc"
fi

backup_job_storage() {
    pvesh get /cluster/backup --output-format json 2>/dev/null | python3 -c '
import json, sys
try:
    jobs = json.load(sys.stdin)
except ValueError:
    jobs = []
for job in jobs:
    if str(job.get("enabled", 1)) != "0" and job.get("storage"):
        print(job["storage"])
        break
'
}

ids=()
for arg in "$@"; do
    case "$arg" in
        -h|--help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *[!0-9]*|"") echo "Ungültige Gast-ID: $arg"; exit 2 ;;
        *) ids+=("$arg") ;;
    esac
done

if systemctl is-active --quiet "$UNIT"; then
    echo "Es läuft bereits ein Backup; der Fortschritt wird angezeigt."
    since="$(systemctl show -p ActiveEnterTimestamp --value "$UNIT")"
else
    storage="$(backup_job_storage || true)"
    if [[ -z "$storage" ]]; then
        echo "FEHLER: Kein aktiver Backup-Job eingerichtet (Rechenzentrum → Backup)."
        exit 1
    fi
    if (( ${#ids[@]} )); then vz=("${ids[@]}"); else vz=(--all 1); fi
    systemctl reset-failed "$UNIT" >/dev/null 2>&1 || true
    since="$(date '+%Y-%m-%d %H:%M:%S')"
    if ! systemd-run --quiet --unit="$UNIT" --description="Proxmox Backup jetzt" \
        --property=Nice=10 "$SELF" --run "$storage" "${vz[@]}"; then
        echo "FEHLER: Backup konnte nicht gestartet werden."
        exit 1
    fi
    echo "Backup gestartet auf Speicher '$storage' ($([[ ${#ids[@]} -gt 0 ]] && echo "Gäste ${ids[*]}" || echo "alle Gäste"))."
fi
echo "Strg+C beendet nur die Anzeige – das Backup läuft weiter."
echo

# Nur die Ausgabe des Dienstes (stdout), ohne doppelte Syslog-Zeilen von vzdump.
journalctl -u "$UNIT" _TRANSPORT=stdout -f -o cat --since "$since" &
follow=$!
stop_follow() { kill "$follow" 2>/dev/null || true; wait "$follow" 2>/dev/null || true; }
trap 'stop_follow; echo; echo "Anzeige beendet. Das Backup läuft weiter; \"proxmox-backup-jetzt\" zeigt es wieder an."; exit 0' INT TERM HUP

while systemctl is-active --quiet "$UNIT"; do
    sleep 3
done
sleep 2
stop_follow
trap - INT TERM HUP

log="$(journalctl -u "$UNIT" _TRANSPORT=stdout -o cat --since "$since" --no-pager 2>/dev/null || true)"
ok=$(grep -oE 'Finished Backup of VM [0-9]+' <<<"$log" | sort -u | wc -l)
failed=$(grep -oE 'Backup of VM [0-9]+ failed' <<<"$log" | sort -u | wc -l)

echo
echo "== Ergebnis"
if grep -q '^\[OK\] Host-Backup' <<<"$log"; then
    echo "✓ Host-Backup gespeichert"
elif grep -q '^\[FEHLER\]' <<<"$log"; then
    echo "! Host-Backup fehlgeschlagen"
    failed=$((failed + 1))
fi
echo "✓ Gäste gesichert: $ok"
if (( failed > 0 )) || ! grep -q 'Backup job finished successfully' <<<"$log"; then
    echo "! Fehler: $failed – Details: journalctl -u $UNIT"
    exit 1
fi
echo "Backup erfolgreich abgeschlossen."
