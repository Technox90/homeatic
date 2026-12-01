#!/usr/bin/env bash
# Offline-Tests für das Release-basierte Self-Update (V184).
# curl und install werden durch Funktionen ersetzt; es gibt keinen Netzwerkzugriff.
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf -- "$WORK"' EXIT

fn="$(sed -n '/^proxmox_self_update_v147() {$/,/^}$/p' "$ROOT/proxmox/proxmox.sh")"
[[ -n "$fn" ]] || { echo "FEHLER: Self-Update-Funktion nicht gefunden"; exit 1; }

fail=0
pass() { echo "OK:     $1"; }
bad()  { echo "FEHLER: $1"; fail=1; }

make_installer() { # <datei> <version> [extra]
    printf '#!/usr/bin/env bash\n# PROXMOX MODULARER KOMPLETT-INSTALLER %s\necho "LAUF %s"\n%s\n' \
        "$2" "$2" "${3:-}" > "$1"
}

run_case() { # <lokal> <release-tag> <datei-version> [extra-zeile] [redirect]
    local self="$WORK/self.sh" remote="$WORK/remote.sh"
    make_installer "$self" "$1"
    make_installer "$remote" "$3" "${4:-}"
    (
        export PROXMOX_SELF_PATH="$self"
        export FAKE_REMOTE="$remote"
        export FAKE_REDIRECT="${5-https://github.com/Technox90/homeatic/releases/tag/$2}"
        export FAKE_BACKUP="$WORK/backup"
        curl() {
            local out="" a
            for a in "$@"; do
                if [[ "$a" == "--head" ]]; then printf '%s' "$FAKE_REDIRECT"; return 0; fi
            done
            while (($#)); do
                [[ "$1" == "-o" ]] && { out="$2"; shift; }
                shift
            done
            cp -- "$FAKE_REMOTE" "$out"
        }
        install() {
            local args=() a
            while (($#)); do
                case "$1" in -o|-g) shift 2 ;; *) args+=("$1"); shift ;; esac
            done
            for a in "${args[@]}"; do
                [[ "$a" == /home/backups/* ]] && a="$FAKE_BACKUP${a#/home/backups}"
                set -- "$@" "$a"
            done
            command install "$@"
        }
        eval "$fn"
        proxmox_self_update_v147
        echo "ALT WEITER"
    ) 2>&1
}

out="$(run_case V184 V185 V185)"
grep -q "LAUF V185" <<<"$out" && grep -q "V184 -> V185" <<<"$out" \
    && pass "neueres Release wird installiert und gestartet" || bad "neueres Release: $out"

out="$(run_case V184 V183 V183)"
grep -q "ALT WEITER" <<<"$out" && grep -q "Kein Update, kein Downgrade" <<<"$out" \
    && pass "älteres Release wird nicht installiert" || bad "Downgrade-Schutz: $out"

out="$(run_case V184 V184 V184 '# lokale Änderung')"
grep -q "ALT WEITER" <<<"$out" && ! grep -q "LAUF" <<<"$out" \
    && pass "gleiche Version überschreibt lokale Datei nicht" || bad "gleiche Version: $out"

out="$(run_case V184 V185 V999)"
grep -q "kein gültiger Proxmox-Installer V185" <<<"$out" && grep -q "ALT WEITER" <<<"$out" \
    && pass "Versionskopf muss zum Release-Tag passen" || bad "Tag-Abgleich: $out"

out="$(run_case V184 V185 V185 'if then fi')"
grep -q "Syntaxprüfung nicht bestanden" <<<"$out" && grep -q "ALT WEITER" <<<"$out" \
    && pass "Syntaxfehler wird abgelehnt" || bad "Syntaxprüfung: $out"

out="$(run_case V184 V185 V185 '' 'https://example.com/releases/tag/V185')"
grep -q "Release konnte nicht ermittelt werden" <<<"$out" && grep -q "ALT WEITER" <<<"$out" \
    && pass "fremde Weiterleitung wird abgelehnt" || bad "Weiterleitung: $out"

out="$(run_case V184 V185 V185 '' '')"
grep -q "Release konnte nicht ermittelt werden" <<<"$out" && grep -q "ALT WEITER" <<<"$out" \
    && pass "GitHub nicht erreichbar: Installer läuft weiter" || bad "offline: $out"

exit "$fail"
