#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="${ROOT}/proxmox/tools/proxmox-auto-updater"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# Only load isolated functions; never run the updater itself in CI.
for fn in short_list pushover_prepare_message manual_notification_due mark_manual_notification_sent build_summary send_summary update_proxmox_host update_ct_apt; do
    source <(sed -n "/^${fn}() {/,/^}/p" "$SCRIPT")
done
STATE_DIR="$TMP/state"
LOG_DIR="$TMP/log"
SUMMARYFILE="$LOG_DIR/summary.txt"
LOGFILE="$LOG_DIR/run.txt"
mkdir -p "$STATE_DIR" "$LOG_DIR"
UPDATED_ITEMS=()
MANUAL_ITEMS=()
FAILED_ITEMS=()

[[ "$(short_list $'vim\ngit')" == "2 Pakete (vim, git)" ]]
long="$(printf 'Änderung 😃\n%.0s' {1..200})"
message="$(pushover_prepare_message "$long" "$LOG_DIR/summary.txt")"
(( $(LC_ALL=C printf '%s' "$message" | wc -c) <= 1000 ))
[[ "$message" == *"$LOG_DIR/summary.txt" ]]
[[ "$(pushover_prepare_message "kurz" /tmp/report)" == "kurz" ]]

# A warning is only throttled after successful delivery, not on first attempt.
manual_notification_due "Kernel-Neustart"
[[ ! -e "$STATE_DIR/manual-warning.sha256" ]]
mark_manual_notification_sent "Kernel-Neustart"
if manual_notification_due "Kernel-Neustart"; then exit 1; fi
manual_notification_due "Andere Warnung"

# Verify failure notifications are high-priority and are not mistaken for manual warnings.
pushover_send() { printf '%s|%s\n' "$1" "$3" >> "$TMP/pushover.txt"; return 0; }
UPDATED_ITEMS=("vim-tiny aktualisiert")
FAILED_ITEMS=("Docker fehlgeschlagen")
MANUAL_ITEMS=()
send_summary
grep -q "Fehler (prüfen):" "$SUMMARYFILE"
grep -q "Proxmox Update-Fehler|1" "$TMP/pushover.txt"
if grep -q "Proxmox: Eingreifen noetig" "$TMP/pushover.txt"; then exit 1; fi

# A failed Pushover request must not suppress the next notification attempt.
rm -f "$STATE_DIR/manual-warning.sha256"
pushover_send() { return 1; }
UPDATED_ITEMS=()
FAILED_ITEMS=()
MANUAL_ITEMS=("Neustart erforderlich")
send_summary
[[ ! -e "$STATE_DIR/manual-warning.sha256" ]]

# Mock APT: an automatic dist-upgrade must not remove Proxmox packages.
apt-get() {
    case "$1:${2:-}" in
        update:*) return 0 ;;
        -s:dist-upgrade) printf '%s\n' 'Remv proxmox-ve [9.0]' 'Inst zlib1g [1] (2 Debian:13)' ;;
        -y:dist-upgrade) touch "$TMP/unsafe-host" ;;
    esac
}
add_manual() { MANUAL_ITEMS+=("$1"); }
MANUAL_ITEMS=()
update_proxmox_host
[[ ! -e "$TMP/unsafe-host" ]]
(( ${#MANUAL_ITEMS[@]} == 1 ))

# NVIDIA-DKMS: add only the default header meta on a default kernel host.
(
    dkms() { echo "nvidia/580, sample-pve, x86_64: installed"; }
    dpkg-query() { [[ "${*: -1}" == proxmox-default-kernel ]] && printf installed; }
    apt-get() {
        case "$*" in
            update) return 0 ;;
            "--no-remove -y install proxmox-default-headers") touch "$TMP/headers" ;;
            "-s dist-upgrade") return 0 ;;
            *) return 99 ;;
        esac
    }
    find() { echo vmlinuz-sample-pve; }
    uname() { echo sample-pve; }
    modinfo() { return 1; }
    add_update() { UPDATED_ITEMS+=("$1"); }
    add_failure() { FAILED_ITEMS+=("$1"); }
    FAILED_ITEMS=() UPDATED_ITEMS=() MANUAL_ITEMS=()
    update_proxmox_host
    [[ -e "$TMP/headers" ]]
    [[ "${FAILED_ITEMS[*]}" == *"NVIDIA-Modul fehlt"* ]]
)

# Mock LXC package operations and reject removals there as well.
pct() {
    if [[ "$1" == exec && "$4" == apt-get && "${5:-}" == -s ]]; then
        echo "Remv libc6 [2]"
    elif [[ "$1" == exec && "$4" == bash ]]; then
        return 0
    else
        touch "$TMP/unsafe-lxc"
    fi
}
MANUAL_ITEMS=()
update_ct_apt 123 Test
[[ ! -e "$TMP/unsafe-lxc" ]]
(( ${#MANUAL_ITEMS[@]} == 1 ))


# Docker healthchecks: simulate readiness, no-healthcheck and permanent timeout.
# Every potentially modifying guest command is replaced by a mock.
source <(sed -n '/^maintenance_guest_script() {/,/^GUEST$/p' "$SCRIPT"; printf '}\n')
health_script="$(maintenance_guest_script)"
MOCKDIR="$TMP/health"
mkdir -p "$MOCKDIR/bin"
cat > "$MOCKDIR/bin/docker" <<'MOCK'
#!/bin/sh
set -eu
case "$1" in
    info) echo /var/lib/docker ;;
    ps) echo test-container ;;
    inspect)
        case "$3" in
            *State.Status*)
                n=$(cat "$MOCKDIR/count")
                n=$((n+1))
                echo "$n" > "$MOCKDIR/count"
                case "$MOCK_HEALTH:$n" in
                    none:*) echo "running none" ;;
                    recover:1|timeout:*) echo "running starting" ;;
                    *) echo "running healthy" ;;
                esac ;;
            *HostConfig*) echo "json-file 10m 3" ;;
            *) echo /test-container ;;
        esac ;;
    image|builder) printf '%s\n' "$1 prune" >> "$MOCKDIR/actions" ;;
    *) exit 99 ;;
esac
MOCK
for cmd in df findmnt apt-get journalctl systemctl sleep; do
    cat > "$MOCKDIR/bin/$cmd" <<'MOCK'
#!/bin/sh
case "$(basename "$0")" in
    findmnt) echo / ;;
    journalctl|apt-get|sleep) echo "$(basename "$0") $*" >> "$MOCKDIR/actions" ;;
    *) : ;;
esac
MOCK
done
chmod +x "$MOCKDIR/bin/"*
health_case() {
    local mode="$1" expected="$2" rc=0
    : > "$MOCKDIR/actions"
    echo 0 > "$MOCKDIR/count"
    MOCKDIR="$MOCKDIR" MOCK_HEALTH="$mode" PATH="$MOCKDIR/bin:$PATH" \
        sh -c "$health_script" > "$MOCKDIR/output" 2>&1 || rc=$?
    [[ "$rc" == "$expected" ]] || { cat "$MOCKDIR/output"; return 1; }
    grep -q '^journalctl --rotate$' "$MOCKDIR/actions"
    grep -q '^apt-get autoclean$' "$MOCKDIR/actions"
}
health_case recover 0
grep -q '^image prune$' "$MOCKDIR/actions"
[[ "$(cat "$MOCKDIR/count")" == 2 ]]
health_case none 0
grep -q '^image prune$' "$MOCKDIR/actions"
[[ "$(cat "$MOCKDIR/count")" == 1 ]]
health_case timeout 42
[[ "$(cat "$MOCKDIR/count")" == 19 ]]
[[ "$(grep -c '^sleep 10$' "$MOCKDIR/actions")" == 18 ]]
if grep -q 'prune' "$MOCKDIR/actions"; then exit 1; fi
echo "Docker health maintenance regression tests: OK"

echo "Proxmox updater offline tests: OK"
