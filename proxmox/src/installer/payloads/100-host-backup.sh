#!/usr/bin/env bash
# proxmox-host-backup (V189)
# Sichert Host-Daten, die vzdump nicht erfasst (Bind-Mounts wie Uptime Kuma,
# Setup-Profile, lokale CA, Passwortdateien, Proxmox-/Netzwerk-Konfiguration),
# als tar.zst auf denselben Speicher wie den Proxmox-Backup-Job.
#
#   proxmox-host-backup              Speicher aus dem ersten aktiven Backup-Job
#   proxmox-host-backup <speicher>   bestimmten Proxmox-Speicher verwenden
#
# Ohne aktiven Backup-Job wird nichts getan (Exit 0). Es bleiben die
# PROXMOX_HOST_BACKUP_KEEP (Standard 14) neuesten Host-Backups erhalten.
set -Eeuo pipefail
umask 077

KEEP="${PROXMOX_HOST_BACKUP_KEEP:-14}"
NODE="$(hostname -s)"
PATHS=(
    /etc/pve
    /etc/vzdump.conf
    /etc/network/interfaces
    /etc/hosts
    /etc/hostname
    /etc/resolv.conf
    /etc/apt/sources.list.d
    /etc/systemd/system
    /etc/cron.d
    /home/Data
    /root/passwort
    /root/.config
    /usr/local/sbin
)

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

storage="${1:-}"
[[ -n "$storage" ]] || storage="$(backup_job_storage || true)"
if [[ -z "$storage" ]]; then
    echo "[INFO] Kein aktiver Backup-Job eingerichtet; Host-Backup übersprungen."
    exit 0
fi
[[ "$storage" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]] || { echo "[FEHLER] Ungültiger Speichername: $storage"; exit 1; }

# pvesm status aktiviert (mountet) den Speicher bei Bedarf.
if ! pvesm status --storage "$storage" >/dev/null 2>&1; then
    echo "[FEHLER] Speicher '$storage' ist nicht verfügbar."
    exit 1
fi
base="$(pvesh get "/storage/$storage" --output-format json 2>/dev/null |
    python3 -c 'import json,sys; print(json.load(sys.stdin).get("path",""))' || true)"
if [[ -z "$base" || ! -d "$base" ]]; then
    echo "[FEHLER] Speicher '$storage' hat keinen Verzeichnispfad (nur Directory/NFS/CIFS möglich)."
    exit 1
fi

target_dir="$base/host-backup/$NODE"
mkdir -p "$target_dir"
stamp="$(date +%Y%m%d-%H%M%S)"
final="$target_dir/host-$NODE-$stamp.tar.zst"
tmp="$target_dir/.host-$NODE-$stamp.tar.zst.tmp"
trap 'rm -f -- "$tmp"' EXIT

rel=()
for path in "${PATHS[@]}"; do
    [[ -e "$path" ]] && rel+=("${path#/}")
done

echo "[INFO] Host-Backup nach $storage: ${PATHS[*]}"
set +e
tar -C / --create --file - --warning=no-file-changed --warning=no-file-removed "${rel[@]}" |
    zstd -q -T0 -3 -o "$tmp"
codes=("${PIPESTATUS[@]}")
set -e
# tar-Exit 1 = Dateien änderten sich während des Lesens (z. B. Logs); kein Fehler.
if (( codes[0] > 1 || codes[1] != 0 )); then
    echo "[FEHLER] Host-Backup fehlgeschlagen (tar=${codes[0]}, zstd=${codes[1]})."
    exit 1
fi
mv -f -- "$tmp" "$final"
chmod 600 "$final" 2>/dev/null || true

mapfile -t old < <(find "$target_dir" -maxdepth 1 -type f -name "host-$NODE-*.tar.zst" | sort | head -n "-$KEEP")
for file in "${old[@]}"; do
    rm -f -- "$file"
done

echo "[OK] Host-Backup: $final ($(du -h "$final" | cut -f1))"
