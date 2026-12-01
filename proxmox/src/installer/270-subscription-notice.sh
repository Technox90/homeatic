# =============================================================================
# PROXMOX SUBSCRIPTION-HINWEIS ENTFERNEN
# =============================================================================
# Basierend auf dem "SUBSCRIPTION NAG"-Teil von:
# https://github.com/community-scripts/ProxmoxVE
# tools/pve/post-pve-install.sh
#
# Bewusst NICHT das gesamte Post-Install-Script starten:
# Repository-, Ceph-, HA-, Upgrade- und Reboot-Einstellungen bleiben unangetastet.
# =============================================================================

install_pve_subscription_nag_removal() {
    header "PROXMOX SUBSCRIPTION-HINWEIS ENTFERNEN"

    local helper="/usr/local/bin/pve-remove-nag.sh"
    local apt_hook="/etc/apt/apt.conf.d/no-nag-script"

    mkdir -p /usr/local/bin /etc/apt/apt.conf.d

    cat > "$helper" <<'EOF'
#!/bin/sh
set -eu

WEB_JS="/usr/share/javascript/proxmox-widget-toolkit/proxmoxlib.js"

if [ -s "$WEB_JS" ] && ! grep -q "NoMoreNagging" "$WEB_JS"; then
    echo "Patching Proxmox Desktop Web UI subscription nag..."
    sed -i \
        -e '/data\.status/ s/!//' \
        -e '/data\.status/ s/active/NoMoreNagging/' \
        "$WEB_JS"
fi

# Proxmox UI-Patch: "HA State" in der Gast-/Template-Übersicht ist bei
# diesem Setup missverständlich, weil HA = Home Assistant verwendet wird.
# Nur das hamanaged-Statusfeld wird auf "PVE-Failover" umbenannt.
# Der DPkg-Hook führt diesen Patch nach pve-manager-Updates erneut aus.
PVE_MANAGER_JS="/usr/share/pve-manager/js/pvemanagerlib.js"

if [ -s "$PVE_MANAGER_JS" ] && command -v python3 >/dev/null 2>&1; then
    python3 - "$PVE_MANAGER_JS" <<'PVEFAILOVERPY'
import pathlib
import re
import sys

path = pathlib.Path(sys.argv[1])
try:
    source = path.read_text(encoding="utf-8")
except Exception:
    raise SystemExit(0)

pattern = re.compile(
    r"(itemId\s*:\s*[\"']hamanaged[\"']\s*,[\s\S]{0,800}?title\s*:\s*)gettext\(\s*[\"']HA State[\"']\s*\)",
    re.MULTILINE,
)

patched, count = pattern.subn(r"\1'PVE-Failover'", source)

if count and patched != source:
    path.write_text(patched, encoding="utf-8")
PVEFAILOVERPY
fi

MOBILE_TPL="/usr/share/pve-yew-mobile-gui/index.html.tpl"
MARKER="<!-- MANAGED BLOCK FOR MOBILE NAG -->"

if [ -f "$MOBILE_TPL" ] && ! grep -qF "$MARKER" "$MOBILE_TPL"; then
    echo "Patching Proxmox Mobile Web UI subscription nag..."

    cat >> "$MOBILE_TPL" <<'MOBILEEOF'
<!-- MANAGED BLOCK FOR MOBILE NAG -->
<script>
  function removeSubscriptionElements() {
    const dialogs = document.querySelectorAll('dialog.pwt-outer-dialog');

    dialogs.forEach(dialog => {
      const text = (dialog.textContent || '').toLowerCase();

      if (text.includes('subscription')) {
        dialog.remove();
      }
    });

    const cards = document.querySelectorAll(
      '.pwt-card.pwt-p-2.pwt-d-flex.pwt-interactive.pwt-justify-content-center'
    );

    cards.forEach(card => {
      const text = (card.textContent || '').toLowerCase();
      const hasButton = card.querySelector('button');

      if (!hasButton && text.includes('subscription')) {
        card.remove();
      }
    });
  }

  const observer = new MutationObserver(removeSubscriptionElements);

  observer.observe(
    document.body,
    {
      childList: true,
      subtree: true
    }
  );

  removeSubscriptionElements();

  setInterval(
    removeSubscriptionElements,
    300
  );

  setTimeout(
    () => {
      observer.disconnect();
    },
    10000
  );
</script>
MOBILEEOF
fi
EOF

    chmod 755 "$helper"
    chown root:root "$helper"

    cat > "$apt_hook" <<'EOF'
DPkg::Post-Invoke { "/usr/local/bin/pve-remove-nag.sh"; };
EOF

    chmod 644 "$apt_hook"
    chown root:root "$apt_hook"

    # Sofort anwenden. Kein apt reinstall nötig.
    "$helper"

    # UI-Prozess neu laden, falls vorhanden.
    if systemctl list-unit-files pveproxy.service >/dev/null 2>&1; then
        systemctl restart pveproxy.service || \
            warn "pveproxy konnte nicht automatisch neu gestartet werden."
    fi

    local desktop="nicht erkannt"
    local mobile="nicht vorhanden"
    local failover_label="nicht erkannt"

    if [[ -f /usr/share/javascript/proxmox-widget-toolkit/proxmoxlib.js ]]; then
        if grep -q "NoMoreNagging" \
            /usr/share/javascript/proxmox-widget-toolkit/proxmoxlib.js; then
            desktop="aktiv"
        else
            desktop="Patch-Muster nicht gefunden"
        fi
    fi

    if [[ -f /usr/share/pve-yew-mobile-gui/index.html.tpl ]]; then
        if grep -qF "<!-- MANAGED BLOCK FOR MOBILE NAG -->" \
            /usr/share/pve-yew-mobile-gui/index.html.tpl; then
            mobile="aktiv"
        else
            mobile="Patch nicht aktiv"
        fi
    fi

    if [[ -f /usr/share/pve-manager/js/pvemanagerlib.js ]]; then
        if grep -q "PVE-Failover" /usr/share/pve-manager/js/pvemanagerlib.js; then
            failover_label="PVE-Failover"
        else
            failover_label="Patch-Muster nicht gefunden"
        fi
    fi

    ok "Subscription-Hinweis: Desktop = ${desktop}, Mobile = ${mobile}"
    ok "PVE-Gaststatus: HA-Status -> ${failover_label}"
    ok "Persistenter DPkg-Hook: ${apt_hook}"
}


