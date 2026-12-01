#!/usr/bin/env bash
# Offline-Test für prune_diagnose_groups_v187 (V187).
set -Eeuo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
eval "$(sed -n '/^prune_diagnose_groups_v187() {$/,/^}$/p' "$ROOT/proxmox/src/installer/030-output-helpers.sh")"
d="$(mktemp -d)"; trap 'rm -rf -- "$d"' EXIT
for i in $(seq 1 14); do
    f="$d/diagnose-dashboard-usv-karte-01-12-20-$(printf %02d "$i").txt"; touch -d "2026-12-01 20:$(printf %02d "$i")" "$f"
    f="$d/diagnose-pve-ups-konfiguration-statusbericht-01-12-21-$(printf %02d "$i")-2.txt"; touch -d "2026-12-01 21:$(printf %02d "$i")" "$f"
done
touch "$d/diagnose-einzeln.txt" "$d/claude-status-20261201-2046.txt" "$d/apt-no-subscription-20261201-202611.log"
mkdir "$d/proxmox-auto-updater"
DIAGNOSE_ROOT="$d" prune_diagnose_groups_v187 "$d" 10
a=$(find "$d" -maxdepth 1 -name 'diagnose-dashboard-usv-karte-*' | wc -l)
b=$(find "$d" -maxdepth 1 -name 'diagnose-pve-ups-konfiguration-statusbericht-*' | wc -l)
[[ "$a" == 10 && "$b" == 10 ]] || { echo "FEHLER: a=$a b=$b"; exit 1; }
[[ -e "$d/diagnose-dashboard-usv-karte-01-12-20-14.txt" && ! -e "$d/diagnose-dashboard-usv-karte-01-12-20-04.txt" ]] || { echo "FEHLER: falsche Dateien"; exit 1; }
for keep in diagnose-einzeln.txt claude-status-20261201-2046.txt apt-no-subscription-20261201-202611.log proxmox-auto-updater; do
    [[ -e "$d/$keep" ]] || { echo "FEHLER: $keep gelöscht"; exit 1; }
done
echo "OK: Diagnose-Logs je Typ begrenzt, andere Dateien unberührt"
