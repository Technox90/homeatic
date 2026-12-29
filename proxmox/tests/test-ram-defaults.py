"""Offline regression for V199 RAM defaults, scoped minima and profile alias."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
src = root / "src/installer"
guest = (src / "140-guest-config.sh").read_text()
helpers = (src / "130-cache-and-storage.sh").read_text()
info = (src / "110-component-selection.sh").read_text()

for expected in (
    'RAM für Home Assistant in GB" "8"',
    'RAM für Paperless/Ollama in GB" "16"',
    'RAM für Pi-hole in GB" "1"',
    'UPTIME "Uptime Kuma" 4 2 12 12',
    'VAULTWARDEN "Vaultwarden" 2 1 8 8',
    'STIRLING "Stirling PDF" 8 4 16 16',
    'RAM für KitchenOwl in GB (mind. 2)" 2',
    'KITCHENOWL_MEMORY >= 2048',
    'PVEUPS "PVE-UPS" 2 512M 8 8 2 512',
    '${PVEUPS_MEMORY} MiB',
):
    assert expected in guest, expected
assert guest.count('default_ram="8"') >= 2
assert 'mindestens 32 GB RAM' in info and 'mindestens 42 GB RAM' in info
assert '--balloon 0' in (src / "170-vm-os-install.sh").read_text()
assert 'get_ram_mb "RAM für ${label} in GB" "$default_memory" "$minimum_memory"' in helpers

def function(name):
    start = helpers.index(name + "() {")
    end = helpers.index("\n}", start) + 2
    return helpers[start:end]

script = "set -eu\nMIN_RAM_MB=1024\n" + function("ram_to_mb") + "\n" + function("get_ram_mb") + "\n"
script += r'''
warn() { :; }
get_value() { printf '%s\n' "$2"; }
[[ "$(get_ram_mb ram 512M 512)" == 512 ]]
[[ "$(get_ram_mb ram 8)" == 8192 ]]
[[ "$(get_ram_mb ram 2048M)" == 2048 ]]
# Return invalid value on first prompt, then valid value; subshell state
# is recorded in a temporary file.
get_value() {
    if [[ ! -e "$1" ]]; then touch "$1"; echo 512M; else echo 1; fi
}
[[ "$(get_ram_mb "$TMP/ordinary" 1 2>/dev/null)" == 1024 ]]
get_value() {
    if [[ ! -e "$1" ]]; then touch "$1"; echo 256M; else echo 512M; fi
}
[[ "$(get_ram_mb "$TMP/ups" 512M 512 2>/dev/null)" == 512 ]]
'''
alias = guest[guest.index('    # V199: alte Profilantworten'):guest.index('    while true; do\n        KITCHENOWL_MEMORY=')]
script += '\ndeclare -A SETUP_PROFILE_VALUES=()\n' + alias
script += r'''
[[ -z "${SETUP_PROFILE_VALUES[RAM für KitchenOwl in GB (mind. 2)]+set}" ]]
SETUP_PROFILE_VALUES["RAM für KitchenOwl in GB (mind. 4)"]=4
''' + alias + r'''
[[ "${SETUP_PROFILE_VALUES[RAM für KitchenOwl in GB (mind. 2)]}" == 4 ]]
SETUP_PROFILE_VALUES["RAM für KitchenOwl in GB (mind. 2)"]=2
''' + alias + r'''
[[ "${SETUP_PROFILE_VALUES[RAM für KitchenOwl in GB (mind. 2)]}" == 2 ]]
'''
with tempfile.TemporaryDirectory() as tmp:
    subprocess.run(["bash", "-c", 'TMP="$1"\n' + script, "bash", tmp], check=True, timeout=10)
print("V199 RAM defaults, minima and profile compatibility: OK")
