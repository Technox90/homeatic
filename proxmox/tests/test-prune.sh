#!/usr/bin/env bash
# Offline-Test für prune_keep_newest_v186 (V186).
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
eval "$(sed -n '/^prune_keep_newest_v186() {$/,/^}$/p' "$ROOT/proxmox/src/installer/030-output-helpers.sh")"
d="$(mktemp -d)"; trap 'rm -rf -- "$d"' EXIT
for i in $(seq -w 1 15); do
    touch "$d/apt-no-subscription-202612${i}-120000.log"
    mkdir "$d/apt-before-no-subscription-202612${i}-120000"
done
touch "$d/andere-datei.log" "$d/apt-no-subscription"
prune_keep_newest_v186 "$d" "apt-no-subscription-" 9
prune_keep_newest_v186 "$d" "apt-before-no-subscription-" 10
logs=$(find "$d" -maxdepth 1 -name 'apt-no-subscription-*' | wc -l)
backups=$(find "$d" -maxdepth 1 -name 'apt-before-no-subscription-*' | wc -l)
[[ "$logs" == 9 && "$backups" == 10 ]] || { echo "FEHLER: logs=$logs backups=$backups"; exit 1; }
[[ -e "$d/apt-no-subscription-20261215-120000.log" && ! -e "$d/apt-no-subscription-20261206-120000.log" ]] \
    || { echo "FEHLER: falsche Dateien gelöscht"; exit 1; }
[[ -e "$d/andere-datei.log" && -e "$d/apt-no-subscription" ]] || { echo "FEHLER: fremde Datei gelöscht"; exit 1; }
prune_keep_newest_v186 "$d/fehlt" "x" 3
echo "OK: Log-/Backup-Begrenzung behält die neuesten Einträge und nichts Fremdes"
