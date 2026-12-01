#!/usr/bin/env bash
# Offline-Test für proxmox-backup-jetzt und proxmox-host-backup (V189).
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
NOW="$ROOT/proxmox/src/installer/payloads/100-backup-now.sh"
HOST="$ROOT/proxmox/src/installer/payloads/100-host-backup.sh"
W="$(mktemp -d)"
trap 'rm -rf -- "$W"' EXIT
mkdir -p "$W/bin" "$W/store"
export STATE="$W/state" STORE="$W/store"
mkdir -p "$STATE"

stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" > "$W/bin/$1"; chmod +x "$W/bin/$1"; }
stub pvesh '
case "$2" in
  /cluster/backup) cat "$STATE/jobs" 2>/dev/null || echo "[]" ;;
  /storage/*) echo "{\"path\":\"$STORE\"}" ;;
esac'
stub pvesm 'exit 0'
# Der Dienst "läuft" noch 2 Abfragen lang, danach ist er beendet.
stub systemctl '
case "$1" in
  is-active) n=$(cat "$STATE/active" 2>/dev/null || echo 0); [[ $n -gt 0 ]] || exit 3; echo $((n-1)) > "$STATE/active"; exit 0 ;;
  show) echo "Tue 2026-12-01 23:16:52 CET" ;;
  reset-failed) exit 0 ;;
esac'
stub systemd-run 'echo "$*" > "$STATE/run-args"; echo 2 > "$STATE/active"'
stub journalctl '
for a; do [[ "$a" == -f ]] && { cat "$STATE/log"; exec sleep 1000; }; done
cat "$STATE/log"'
# zstd fehlt in manchen Testumgebungen: dann gzip als Ersatz (nur für den Test).
if ! command -v zstd >/dev/null 2>&1; then
    stub zstd 'out=""; dec=0; for a; do case "$a" in -o) :;; -d*) dec=1;; esac; done
    if [[ $dec == 1 ]]; then exec gzip -dc "${@: -1}"; fi
    while (($#)); do [[ "$1" == -o ]] && out="$2"; shift; done; gzip -c > "$out"'
fi
stub sleep 'if [[ "$1" == 1000 ]]; then exec /bin/sleep 1000; fi; exit 0'

run_now() { PATH="$W/bin:$PATH" timeout 20 bash "$NOW" "$@"; }

fail=0
pass() { echo "OK:     $1"; }
bad()  { echo "FEHLER: $1"; fail=1; }

# 1) Kein Backup-Job: sauberer Hinweis
out="$(run_now 2>&1)" && rc=0 || rc=$?
[[ $rc == 1 ]] && grep -q "Kein aktiver Backup-Job" <<<"$out" && pass "ohne Backup-Job klare Meldung" || bad "ohne Job: rc=$rc $out"

# 2) Erfolgreiches Backup: startet, zeigt Log, beendet sich selbst mit Exit 0
echo '[{"id":"backup-taeglich","enabled":1,"storage":"nas-backup","all":1}]' > "$STATE/jobs"
printf '%s\n' "== Host-Backup" "[OK] Host-Backup: /x/host.tar.zst (1M)" "== Gäste-Backup" \
  "INFO: Finished Backup of VM 101 (00:02:56)" "INFO: Finished Backup of VM 103 (00:00:19)" \
  "INFO: Backup job finished successfully" > "$STATE/log"
start=$(date +%s)
out="$(run_now 2>&1)" && rc=0 || rc=$?
dur=$(( $(date +%s) - start ))
[[ $rc == 0 && $dur -lt 15 ]] && grep -q "Gäste gesichert: 2" <<<"$out" && grep -q "Host-Backup gespeichert" <<<"$out" \
  && pass "beendet sich selbst nach Abschluss (${dur}s), Zusammenfassung stimmt" || bad "Erfolg: rc=$rc dur=$dur $out"
grep -q -- "--run nas-backup --all 1" "$STATE/run-args" && pass "Speicher aus Backup-Job, alle Gäste" || bad "Argumente: $(cat "$STATE/run-args")"

# 3) Einzelne Gäste
run_now 101 110 >/dev/null 2>&1 || true
grep -q -- "--run nas-backup 101 110" "$STATE/run-args" && pass "nur gewählte Gäste" || bad "IDs: $(cat "$STATE/run-args")"

# 4) Ungültige ID
out="$(run_now 10a 2>&1)" && rc=0 || rc=$?
[[ $rc == 2 ]] && pass "ungültige Gast-ID abgelehnt" || bad "ID-Prüfung rc=$rc"

# 5) Fehlgeschlagener Gast -> Exit 1
printf '%s\n' "INFO: Finished Backup of VM 101 (00:02:56)" "ERROR: Backup of VM 103 failed - x" "INFO: Backup job finished with errors" > "$STATE/log"
out="$(run_now 2>&1)" && rc=0 || rc=$?
[[ $rc == 1 ]] && grep -q "Fehler: 1" <<<"$out" && pass "Fehler werden gemeldet (Exit 1)" || bad "Fehlerfall rc=$rc $out"

# 6) Läuft bereits: kein zweiter Start
rm -f "$STATE/run-args"; echo 1 > "$STATE/active"
printf '%s\n' "INFO: Finished Backup of VM 101 (00:02:56)" "INFO: Backup job finished successfully" > "$STATE/log"
out="$(run_now 2>&1)" || true
[[ ! -e "$STATE/run-args" ]] && grep -q "läuft bereits" <<<"$out" && pass "laufendes Backup wird nur angezeigt" || bad "Doppelstart"

# 7) Host-Backup: Archiv, Inhalt, Aufbewahrung
src="$W/src"; mkdir -p "$src"; echo data > "$src/kuma.db"
# Nur den Testordner sichern (keine echten Systempfade der Testumgebung).
awk -v src="$src" '/^PATHS=\(/{print "PATHS=(" src ")"; skip=1; next} skip&&/^\)/{skip=0; next} !skip' "$HOST" > "$W/host.sh"
for i in $(seq 1 16); do touch "$STORE/dummy"; mkdir -p "$STORE/host-backup/$(hostname -s)"; touch "$STORE/host-backup/$(hostname -s)/host-$(hostname -s)-202601$(printf %02d "$i")-000000.tar.zst"; done
out="$(PATH="$W/bin:$PATH" bash "$W/host.sh" nas-backup 2>&1)" && rc=0 || rc=$?
newest="$(find "$STORE/host-backup" -name 'host-*.tar.zst' | sort | tail -1)"
n=$(find "$STORE/host-backup" -name 'host-*.tar.zst' | wc -l)
[[ $rc == 0 && $n == 14 ]] && [[ "$(PATH="$W/bin:$PATH" zstd -dc "$newest" | tar -t)" == *kuma.db* ]] \
  && pass "Host-Backup enthält Daten, 14 neueste bleiben" || bad "Host-Backup rc=$rc n=$n $out"
out="$(PATH="$W/bin:$PATH" STATE="$W/none" bash "$HOST" 2>&1)" && rc=0 || rc=$?
[[ $rc == 0 ]] && grep -q "übersprungen" <<<"$out" && pass "Host-Backup ohne Job: übersprungen" || bad "ohne Job rc=$rc"

exit "$fail"
