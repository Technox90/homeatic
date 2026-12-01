configure_pve_ups_policy_and_report_v58() {
    header "PVE-UPS · SHUTDOWN-LOGIK / STATUSBERICHT"
    local patch="/tmp/pve-ups-policy-report-v58.$$"
    cat > "$patch" <<'__PVE_V58_UPS_CONFIG_REPORT__'
#@embed installer/payloads/260-pve-ups-config-report.sh
__PVE_V58_UPS_CONFIG_REPORT__
    chmod 700 "$patch"
    PVEUPS_CTID="$PVEUPS_ID" INSTALL_SECRET_STAMP_V107="$INSTALL_SECRET_STAMP_V107" bash "$patch"
    rm -f "$patch"
}

configure_pve_ups_notifications_de_v59() {
    header "PVE-UPS · BENACHRICHTIGUNGEN DEUTSCH"
    local patch="/tmp/pve-ups-notify-de-v59.$$"
    cat > "$patch" <<'__PVE_V59_NOTIFY_DE__'
#!/usr/bin/env bash
set -Eeuo pipefail

STAMP="$(date +%d-%m-%H-%M)"
LOGFILE="/home/diagnose/diagnose-pve-ups-benachrichtigungen-de-${STAMP}.txt"

if [[ -e "$LOGFILE" ]]; then
    N=2
    while [[ -e "/home/diagnose/diagnose-pve-ups-benachrichtigungen-de-${STAMP}-${N}.txt" ]]; do
        N=$((N + 1))
    done
    LOGFILE="/home/diagnose/diagnose-pve-ups-benachrichtigungen-de-${STAMP}-${N}.txt"
fi

exec > >(tee -a "$LOGFILE") 2>&1

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Bitte als root auf dem Proxmox-Host ausführen."
    exit 1
}

detect_pveups_ct() {
    if [[ -n "${PVEUPS_CTID:-}" ]]; then
        printf '%s\n' "$PVEUPS_CTID"
        return 0
    fi

    local id=""
    id="$(
        pct list 2>/dev/null |
        awk '
            NR > 1 {
                name=tolower($3)
                if (
                    name == "pve-ups"
                    || name == "pve-usv"
                    || name ~ /^pve[-_]?ups/
                    || name ~ /^pve[-_]?usv/
                ) {
                    print $1
                    exit
                }
            }
        '
    )"

    if [[ -n "$id" ]]; then
        printf '%s\n' "$id"
        return 0
    fi

    while read -r candidate; do
        [[ "$candidate" =~ ^[0-9]+$ ]] || continue
        if pct config "$candidate" 2>/dev/null |
           grep -Eq 'ip=192\.168\.178\.111(/|,|$)'; then
            printf '%s\n' "$candidate"
            return 0
        fi
    done < <(
        pct list 2>/dev/null |
        awk 'NR > 1 {print $1}'
    )

    return 1
}

CTID="$(detect_pveups_ct)" || {
    echo "FEHLER: PVE-UPS-LXC wurde nicht gefunden."
    echo "Alternativ: PVEUPS_CTID=<CT-ID> $0"
    exit 1
}

PATCHER="/tmp/pve-usv-notify-de-patch.py"
UNIT="/tmp/pve-usv-notify-de-patch.service"
DROPIN="/tmp/pve-usv-notify-de.conf"

echo "============================================================"
echo " PVE-UPS JSON-BENACHRICHTIGUNGEN DEUTSCH"
echo "============================================================"
echo
echo "CT: $CTID"
echo
echo "Nur JSON-Webhooks:"
echo "  - Betreff + Meldung Deutsch"
echo "  - bekannte Statuswerte Deutsch"
echo "  - true/false -> Ja/Nein"
echo "  - null-Werte rekursiv entfernen"
echo "  - Shutdown-Engine bleibt unverändert"
echo

cat > "$PATCHER" <<'__PATCHER_PY__'
#!/usr/bin/env python3
from __future__ import annotations

from pathlib import Path
import py_compile
import re
import shutil
import sys

NOTIFY = Path("/opt/pve-usv/app/notify.py")
MARKER = "PVE_UPS_JSON_DE_V1"

if not NOTIFY.is_file():
    print(f"FEHLER: {NOTIFY} wurde nicht gefunden.", file=sys.stderr)
    raise SystemExit(1)

src = NOTIFY.read_text(encoding="utf-8")

if MARKER in src:
    print("[OK] Deutsche JSON-Webhook-Schicht ist bereits aktiv.")
    raise SystemExit(0)

backup = NOTIFY.with_suffix(".py.pre-de")
if not backup.exists():
    shutil.copy2(NOTIFY, backup)

if "import re\n" not in src:
    anchor = "import logging\n"
    if anchor not in src:
        print("FEHLER: Import-Anker in notify.py fehlt.", file=sys.stderr)
        raise SystemExit(1)
    src = src.replace(anchor, anchor + "import re\n", 1)

render = re.search(
    r'def _render_json\(subject: str, body: str, severity: str, payload: dict\) -> dict:\n'
    r'.*?\n\n(?=def _render_teams\()',
    src,
    re.S,
)

if not render:
    print(
        "FEHLER: _render_json() entspricht nicht der erwarteten "
        "PVE-UPS-Struktur. Datei bleibt unverändert.",
        file=sys.stderr,
    )
    raise SystemExit(1)

replacement = r__PATCHER_PY__

cat > "$UNIT" <<'__UNIT__'
[Unit]
Description=PVE-UPS deutsche JSON-Webhook-Schicht anwenden
Before=pve-usv.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/pve-usv-notify-de-patch
__UNIT__

cat > "$DROPIN" <<'__DROPIN__'
[Unit]
Requires=pve-usv-notify-de-patch.service
After=pve-usv-notify-de-patch.service
__DROPIN__

if ! pct status "$CTID" 2>/dev/null | grep -q 'status: running'; then
    pct start "$CTID"
    sleep 5
fi

pct push "$CTID" "$PATCHER" \
    /usr/local/sbin/pve-usv-notify-de-patch \
    -perms 0755 >/dev/null

pct push "$CTID" "$UNIT" \
    /etc/systemd/system/pve-usv-notify-de-patch.service \
    -perms 0644 >/dev/null

pct exec "$CTID" -- mkdir -p \
    /etc/systemd/system/pve-usv.service.d

pct push "$CTID" "$DROPIN" \
    /etc/systemd/system/pve-usv.service.d/20-notify-de.conf \
    -perms 0644 >/dev/null

echo "===== PATCH ANWENDEN ====="

pct exec "$CTID" -- \
    /usr/local/sbin/pve-usv-notify-de-patch

pct exec "$CTID" -- \
    /opt/pve-usv/venv/bin/python \
    -m py_compile \
    /opt/pve-usv/app/notify.py

pct exec "$CTID" -- systemctl daemon-reload
pct exec "$CTID" -- systemctl restart pve-usv.service

sleep 4

pct exec "$CTID" -- systemctl is-active --quiet pve-usv.service

pct exec "$CTID" -- grep -Fq \
    "PVE_UPS_JSON_DE_V1" \
    /opt/pve-usv/app/notify.py

pct exec "$CTID" -- \
    curl -fsS \
    --connect-timeout 3 \
    --max-time 8 \
    http://127.0.0.1:8080/api/status \
    >/dev/null

echo "[OK] Deutsche JSON-Schicht aktiv."
echo "[OK] PVE-UPS erreichbar."
echo
echo "Die systemd-Abhängigkeit prüft den Patch vor PVE-UPS-Starts erneut."
echo "Wird notify.py bei einem Update ersetzt, wird der Patch beim nächsten"
echo "Service-Start erneut angewendet, solange die Upstream-Struktur kompatibel ist."
echo
echo "Log:"
echo "  $LOGFILE"
__PVE_V59_NOTIFY_DE__
    chmod 700 "$patch"
    PVEUPS_CTID="$PVEUPS_ID" bash "$patch"
    rm -f "$patch"
}

# =============================================================================
# PVE-UPS · AKTUELLSTEN RELEASE SICHERSTELLEN V63
# =============================================================================

pve_ups_installed_version_v63() {
    local ctid="$1"

    pct exec "$ctid" -- \
        curl -fsS \
        --connect-timeout 3 \
        --max-time 8 \
        http://127.0.0.1:8080/api/status 2>/dev/null |
    python3 -c '
import json
import sys

try:
    data=json.load(sys.stdin)
except Exception:
    raise SystemExit(0)

value=(
    data.get("version")
    or (data.get("appliance") or {}).get("version")
    or ""
)

print(str(value).strip())
'
}

pve_ups_latest_release_v63() {
    curl -fsSL \
        --connect-timeout 10 \
        --max-time 25 \
        https://api.github.com/repos/ffind-dev/pve-ups/releases/latest |
    python3 -c '
import json
import sys

try:
    data=json.load(sys.stdin)
except Exception:
    raise SystemExit(0)

print(str(data.get("tag_name") or "").strip())
'
}

normalize_version_v63() {
    local value="$1"

    value="${value#v}"
    value="${value#V}"

    printf '%s\n' "$value"
}

ensure_pve_ups_latest_v63() {
    local latest=""
    local installed=""
    local latest_norm=""
    local installed_norm=""

    header "PVE-UPS · AKTUELLSTEN STAND PRÜFEN"

    latest="$(pve_ups_latest_release_v63 || true)"
    installed="$(pve_ups_installed_version_v63 "$PVEUPS_ID" || true)"

    latest_norm="$(normalize_version_v63 "$latest")"
    installed_norm="$(normalize_version_v63 "$installed")"

    if [[ -n "$latest_norm" && -n "$installed_norm" && "$latest_norm" == "$installed_norm" ]]; then
        ok "PVE-UPS ist bereits aktuell: ${installed}"
        return 0
    fi

    if [[ -n "$latest" ]]; then
        echo "Aktuellstes GitHub-Release: $latest"
    else
        warn "Aktuellstes GitHub-Release konnte vor dem Update nicht ermittelt werden."
    fi

    if [[ -n "$installed" ]]; then
        echo "Installierter Stand:       $installed"
    else
        echo "Installierter Stand:       wird durch Community-Updater geprüft"
    fi

    echo
    echo "Starte den offiziellen Community-Scripts App-Updater"
    echo "gezielt nur für PVE-UPS CT ${PVEUPS_ID} ..."

    if ! \
        var_backup=no \
        var_container="$PVEUPS_ID" \
        var_unattended=yes \
        var_skip_confirm=yes \
        var_auto_reboot=no \
        var_continue_on_error=no \
        run_remote_script_v184 \
            https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/tools/pve/update-apps.sh
    then
        warn "Community-App-Updater meldete einen Fehler."

        # Der initiale Community-Scripts Installer lädt bereits den aktuellen
        # Release. Deshalb jetzt nicht blind eine funktionierende Neuinstallation
        # zerstören, sondern unten explizit die Version verifizieren.
    fi

    sleep 4

    latest="$(pve_ups_latest_release_v63 || true)"
    installed="$(pve_ups_installed_version_v63 "$PVEUPS_ID" || true)"

    latest_norm="$(normalize_version_v63 "$latest")"
    installed_norm="$(normalize_version_v63 "$installed")"

    if [[ -n "$latest_norm" && -n "$installed_norm" ]]; then
        if [[ "$latest_norm" == "$installed_norm" ]]; then
            ok "PVE-UPS aktueller Release aktiv: ${installed}"
            return 0
        fi

        die "PVE-UPS ist nicht auf dem neuesten Release. Installiert=${installed} · Aktuell=${latest}"
    fi

    if [[ -n "$installed" ]]; then
        warn "Installierte PVE-UPS-Version erkannt (${installed}), der GitHub-Latest-Tag konnte aber nicht sicher verglichen werden."
        return 0
    fi

    die "PVE-UPS-Version konnte nach Installation/Update nicht ermittelt werden."
}

install_pve_ups_community() {
    header "PVE-UPS INSTALLIEREN"

    # Keine zweite Shutdown-Appliance anlegen oder eine vorhandene umkonfigurieren.
    local existing_id
    for existing_id in $(pct list | awk 'NR>1 {print $1}'); do
        if [[ "$(pct config "$existing_id" | awk '/^hostname: / {print tolower($2)}')" == "pve-ups" ]]; then
            warn "PVE-UPS bereits in CT ${existing_id} vorhanden; Neuinstallation übersprungen."
            PVEUPS_SKIPPED=1
            INSTALL_PVEUPS=0
            return 0
        fi
    done

    if ! community_pve_ups_available; then
        if (( OPTIMAL_INSTALL )); then
            die "PVE-UPS ist während der Optimal-Installation nicht mehr verfügbar."
        fi
        warn "PVE-UPS ist aktuell nicht freigegeben; Installation wird übersprungen."
        PVEUPS_SKIPPED=1
        INSTALL_PVEUPS=0
        return 0
    fi

    install_community_generated_lxc \
        "PVE-UPS" \
        "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/pve-ups.sh" \
        "$PVEUPS_ID" "pve-ups" "$PVEUPS_CIDR" \
        "$PVEUPS_CORES" "$PVEUPS_MEMORY" "$PVEUPS_DISK" "$PVEUPS_ROOT_PASS"

    configure_lxc_web_port80 \
        "$PVEUPS_ID" \
        "PVE-UPS" \
        "http" \
        "8080"

    PVEUPS_INSTALLED=1

    # V63:
    # Nach der Community-Erstinstallation noch einmal explizit den
    # Community App-Updater für genau diesen CT ausführen und den aktiven
    # PVE-UPS-Stand gegen GitHub "releases/latest" verifizieren.
    ensure_pve_ups_latest_v63

    # V58: aktuelle NAS/NUT-Konfiguration, Shutdown-Schwellen,
    # minimaler PVE-API-Token und interner 12h-Statusbericht.
    configure_pve_ups_policy_and_report_v58
    configure_pve_ups_notifications_de_v59

    ok "PVE-UPS installiert und vorkonfiguriert."
    echo "Web: http://${PVEUPS_IP}/"
    echo "Intern: HTTP 8080 hinter nginx."
    echo "NUT: 192.168.178.20:3493 / ups"
    echo "Statusbericht: 08:00 + 20:00 (lokale Zeitzone)"
}

