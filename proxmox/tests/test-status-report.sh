#!/usr/bin/env bash
# Offline-Test für proxmox-status-report (V187) mit nachgebauten PVE-Befehlen.
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
REPORT="$ROOT/proxmox/src/installer/payloads/100-status-report.py"
WORK="$(mktemp -d)"
trap 'rm -rf -- "$WORK"' EXIT
mkdir -p "$WORK/bin" "$WORK/diag"

stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" > "$WORK/bin/$1"; chmod +x "$WORK/bin/$1"; }

# Szenario wird über Umgebungsvariablen gesteuert.
stub pveversion 'echo "pve-manager/9.3.1/test (running kernel: 7.0.14-31-pve)"'
stub qm 'if [[ "${FAKE_QGA:-ok}" == ok ]]; then exit 0; else exit 1; fi'
stub systemctl 'if [[ "$1" == "--failed" ]]; then printf "%s\n" ${FAKE_FAILED:-}; else echo "x x x x x proxmox-auto-updater.timer proxmox-auto-updater.service"; fi'
stub apt-get 'for p in ${FAKE_UPGRADES:-}; do echo "Inst $p [1] (2 Debian)"; done'
stub journalctl 'echo "Dec 01 00:03:35 pve qm[1]: VM 101 qga command failed"'
stub pvesh '
case "$2" in
  /cluster/resources) echo "[{\"vmid\":101,\"type\":\"qemu\",\"name\":\"homeassistant\",\"status\":\"running\",\"mem\":4,\"maxmem\":16,\"node\":\"$(hostname -s)\"},{\"vmid\":103,\"type\":\"lxc\",\"name\":\"pihole\",\"status\":\"${FAKE_CT_STATUS:-running}\",\"mem\":1,\"maxmem\":4,\"disk\":${FAKE_CT_DISK:-2},\"maxdisk\":10,\"node\":\"$(hostname -s)\"}]" ;;
  */qemu/101/config) echo "{\"onboot\":1,\"agent\":\"1\"}" ;;
  */lxc/103/config) echo "{\"onboot\":1}" ;;
  */storage) echo "[{\"storage\":\"local\",\"type\":\"dir\",\"active\":1,\"enabled\":1,\"total\":100,\"used\":40},{\"storage\":\"local-lvm\",\"type\":\"lvmthin\",\"active\":1,\"enabled\":1,\"total\":100,\"used\":9}]" ;;
  /cluster/backup) if [[ -n "${FAKE_JOBS:-}" ]]; then echo "$FAKE_JOBS"; else echo "[{\"id\":\"backup-1\",\"enabled\":1,\"schedule\":\"02:00\",\"storage\":\"nas\",\"all\":1}]"; fi ;;
  */tasks) echo "[{\"starttime\":$(date +%s),\"status\":\"OK\",\"id\":\"\"}]" ;;
  *) exit 1 ;;
esac'

run_report() {
    PATH="$WORK/bin:$PATH" PROXMOX_STATUS_DIR="$WORK/diag" python3 "$REPORT" --check "$@"
}

fail=0
pass() { echo "OK:     $1"; }
bad()  { echo "FEHLER: $1"; fail=1; }

out="$(run_report)" && rc=0 || rc=$?
[[ $rc == 0 ]] && grep -q "Keine Warnungen" <<<"$out" && grep -q "Guest Agent ok" <<<"$out" \
    && pass "gesunder Host: keine Warnungen, Exit 0" || bad "gesunder Host (rc=$rc): $out"
ls "$WORK/diag"/proxmox-status-*.txt >/dev/null 2>&1 && pass "Bericht gespeichert" || bad "Bericht nicht gespeichert"

out="$(FAKE_QGA=fail FAKE_FAILED="pve-ups-report.service" FAKE_CT_STATUS=stopped FAKE_JOBS='[]' run_report)" && rc=0 || rc=$?
[[ $rc == 1 ]] \
    && grep -q "Guest Agent antwortet nicht" <<<"$out" \
    && grep -q "Dienst fehlgeschlagen: pve-ups-report.service" <<<"$out" \
    && grep -q "LXC 103 (pihole) läuft nicht, obwohl Autostart aktiv ist" <<<"$out" \
    && grep -q "Kein aktiver Backup-Job" <<<"$out" \
    && pass "Probleme werden erkannt, Exit 1" || bad "Problemfall (rc=$rc): $out"

out="$(FAKE_CT_DISK=9 FAKE_UPGRADES="proxmox-kernel-7.0 curl" run_report)" && rc=0 || rc=$?
grep -q "Disk zu 90% belegt" <<<"$out" && grep -q "2 Paket-Updates ausstehend (inkl. Kernel" <<<"$out" \
    && pass "Gast-Disk und Kernel-Updates" || bad "Disk/Updates: $out"

for i in $(seq 1 12); do touch "$WORK/diag/proxmox-status-20260101-0000$(printf %02d "$i").txt"; done
run_report >/dev/null 2>&1 || true
n=$(find "$WORK/diag" -name 'proxmox-status-*.txt' | wc -l)
[[ "$n" == 10 ]] && pass "nur 10 Berichte bleiben erhalten" || bad "Berichte: $n"

grep -qiE 'passwort|token|secret' <<<"$(run_report 2>&1 || true)" && bad "Bericht enthält Geheimnis-Begriffe" || pass "keine Passwörter/Tokens im Bericht"

exit "$fail"
