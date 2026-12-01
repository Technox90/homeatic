#!/usr/bin/env bash
set -Eeuo pipefail

# =============================================================================
# PROXMOX MODULARER KOMPLETT-INSTALLER @INSTALLER_VERSION@
# =============================================================================
# HINWEIS: Diese Datei wird erzeugt. Quellen: proxmox/src/installer/
#          Änderungen dort vornehmen, dann: python3 proxmox/build.py
# Kompaktes Hauptmenü (V107):
#   O = Optimale Installation
#   1 = Basis-Systeme
#   2 = Apps & Dienste
#   3 = Monitoring & Infrastruktur
#   4 = Automation & Security
#   5 = VMs / Betriebssysteme
#   6 = Wartung & Einstellungen
#   7 = Reset / Neuaufbau
#   I = Info / Diagnose
#
# Die bisherigen internen Aktionscodes bleiben erhalten und werden nur noch
# über die thematischen Untermenüs aufgerufen. Dadurch bleibt die bestehende
# Installationslogik unverändert.
#   V96: PVE-UPS wird bei Basis-Paket, Alles installieren und KOMPLETT NEU immer mit eingeplant
#   V104: Unbound wird nach Erzeugung der 5335-Konfiguration explizit neu gestartet und geprüft
#   V105: Pi-hole FTL-Datenbank wird vom Dashboard nur read-only geöffnet; fehlende DB wird nie erzeugt
#   V106: kompaktes, thematisch gruppiertes Hauptmenü mit Untermenüs und empfohlenen Auswahlen
#   V107: Voll-Audit, Storage-Preflight + 10% Reserve, größere Root-Disks, Secret-Dateien, Healthchecks
#   V108: finaler statischer Audit, DNS-/Storage-/Preflight-Härtung, konsistente Doku und Abschlussprüfungen
#   V109: Start-Preflight erzwingt PVE No-Subscription, deaktiviert Enterprise/PVE-Test und prüft APT vor dem Menü
#   V110: Info-Menü set -u-sicher; Ceph-Repo-Cleanup ohne APT-Warnung; OpenRGB via offizieller AppImage statt inkompatiblem Trixie-DEB
#   V111: OpenRGB-AppImage Runtime-Fix für headless Proxmox (libEGL/libGL), Runtime-Preflight vor systemd-Start
#   V112: ungültige Dateien aus APT sources.list.d werden gesichert/entfernt; Script relokalisiert sich sicher aus APT-Verzeichnis
#   V113: Pi-hole Exporter v1.2.0 im Pi-hole-LXC; Prometheus-Scrape + Healthchecks + Passwort-Sync
#   V115: Pi-hole Standardlisten fest integriert: HaGeZi Pro/TIF + Homeatic/HaGeZi Allowlisten
#   V116: Auto-Updater erst nach No-Subscription/APT-Preflight installieren; Fresh-PVE Enterprise-401 behoben
#   V117: PVE-UPS-Verfügbarkeitsfunktion vor Optimal-Preflight verschoben; Version im Hauptmenü sichtbar
#   V118: Versionsanzeige im Hauptmenü ergänzt; Installer-Version zentral auf V118 angehoben
#   V119: Docker-LXC Bootstrap quoting gehärtet; awk/sed/printf lösen kein set -u/$4 mehr aus
#   V120: Einzelne VM/LXC-Löschbestätigungen nur noch über die numerische Gast-ID
#   V121: Destruktive Textbestätigungen gekürzt: KOMPLETT NEU -> NEU, PROXMOX AUF NULL -> NULL
#   V122: Pi-hole Exporter ohne hart codierten /app-Pfad; Start über Image-CMD + BIND_ADDR/PORT
#   V123: Dashboard-Webdienst mit 30-s-Readiness-Test, DB-unabhängigem /api/info und automatischer Fehlerdiagnose
#   V124: Dashboard systemd-NAMESPACE-Fix; /var/lib/pve-sensor-dashboard-web wird vor jedem Webdienst-Start angelegt
#   V125: PVE-UPS Standardprofil aus PDF + Proxmox Benutzer pve-ups@pve, Token pve-ups, Rolle UPSPower
#   V126: Pi-hole Listenimport mit docker exec -i + Verifikation; lokale DNS-/CNAME-Einträge aus GitHub
#   V127: CNAME-DNS-Verifikation auf kanonische dig-Argumentreihenfolge korrigiert
#   V128: Dashboard-Seitenmenü um dezenten GitHub-Verweis unterhalb von Einstellungen ergänzt
#   V129: Pi-hole SQLite-Kommandos korrigiert; ungültige Option -ni vollständig entfernt
#   V130: Pi-hole Local-DNS-Sync aus Proxmox-Gästen + Dashboard; Watcher + 10-Minuten-Fallback
#   V131: Pi-hole-v6 Local DNS auf offizielles dns.hosts umgestellt; WebUI zeigt synchronisierte IP/Host-Einträge
#   V132: Dashboard-Farbschema über Einstellungen anpassbar; persistente Theme-Farben mit Live-Vorschau
#   V133: bestehende Dashboard-Installationen auf Theme-UI/API migrieren; Einstellungen/GitHub direkt sichtbar
#   V134: Dashboard-Footer wieder unten; bestehende bekannte Web-CTs beim Update automatisch als fehlende Links ergänzen
#   V135: Paperless HTTPS-Reverse-Proxy/CSRF-Konfiguration repariert; bestehende Paperless-CTs automatisch migrieren
#   V136: Paperless allauth Client-IP hinter nginx korrigiert; X-Real-IP statt HTTP_X_REAL_IP
#   V137: Paperless Neuinstallation enthält vollständige HTTPS/CSRF/allauth-Proxy-Konfiguration + Abschlussprüfung
#   V138: Paperless NAS-Inbox auf NFS per Consumer-Polling überwachen; Inbox-Zugriff bei Installation prüfen
#   V139: Proxmox-Dateilayout + externes Dashboard-Quellpaket; Secrets/Downloads/Image-Cache sauber getrennt
#   V140: vollständige Dashboard-Logik als versionsgebundenes GitHub-Modul ausgelagert
#   V141: Auto-Updater und Pushover getrennt; Update-Uhrzeit frei änderbar; Pushover-Menü im TUI-Stil
#   V142: Zurück aus Auto-Updater/Pushover kehrt in den Master-Installer zurück statt ihn zu beenden
#   V143: Paperless-NAS wird bei externer Ablage direkt im Paperless-CT per NFS4 gemountet; kein PVE-Host-Mount/mp4 mehr
#   V144: Installer-Artefakte konsistent unter /home: downloads, backups, diagnose; aktive Secrets bleiben unter /root/passwort
#   V146: Pi-hole-Logs korrigiert; Auto-Updater entdoppelt; externe URL-/TLS-Verwaltung als separates Tool
#   V147: Installer prüft sich beim Start gegen GitHub main, validiert Updates, sichert Altstand und startet automatisch neu
#   V148: Stirling PDF verwendet offiziellen GHCR-Pfad; bestehende Compose-Installationen werden beim Updater sicher migriert
#   V171: Update-Klingelton (sanft, 2,5 s, 50 %); numerischer aktueller GitHub-Stand
#   V155: Paperless-Reparatur erhält öffentliche URL, CSRF, Hosts und CORS; kein erzwungener Recreate
#   V154: Logo-Menü vergrößert; sichtbarer Rahmen/Button-Hintergrund entfernt, Klickfläche bleibt erhalten
#   V153: Toolbar neu aufgebaut: links Hamburger+Logo als Menü-Toggle, LIVE/USV mittig, Neustart/Herunterfahren rechts
#   V152: Dashboard-Updates bleiben in-place; kein Rücksetzen auf V139 und keine Legacy-Migrationen auf aktuellem Stand
#   V151: Dashboard-Branding generisch; Updates überschreiben logo.png/favicon.png niemals
#   V150: Dashboard-Name/Logo bei Installation wählbar; feste Toolbar und transparentes PNG-Favicon
#   V149: Uptime Kuma erhält als Standard-Subdomain up.<domain> statt uptime.<domain>
#   V98: Standardressourcen angepasst: Uptime Kuma 4/4/4, Stirling PDF 8/8/8
#   V99: Paperless NAS-Eingangsordner standardmäßig /volume1/Rechnungen/inbox
#   V101: O = Optimale Installation · kompletter Guest-Reset + fester Optimal-Stack unattended; nur NAS interaktiv
#   V101: Proxmox Gaststatus "HA-Status" wird updatefest als "PVE-Failover" angezeigt
#   V102: Paperless-NAS-Fix · /opt/paperless wird vor Compose-Push immer angelegt und validiert
#
# Dashboard:
#   - ohne Login abrufbar
#   - Neustart / Herunterfahren nur mit Steuer-Code
#   - Historie: 1h / 6h / 12h / 24h / 7 Tage / 1 Monat
#   - CPU, RAM, Swap, Load, Netzwerk, Disk-I/O, VM/LXC
#   - CPU/Mainboard/VRM/PCH/Lüfter/Laufwerk-Sensoren soweit verfügbar
#   - CPU-Package-Leistung über RAPL soweit verfügbar
#   - GPU-Leistung/Temperatur soweit verfügbar
#   - Gesamtleistung über IPMI/DCMI soweit vom Mainboard/BMC unterstützt
#
# Proxmox Host:
#   - Subscription-Hinweis automatisch entfernen
#   - Desktop- und Mobile-WebUI
#   - DPkg-Hook stellt Patch nach Paketupdates erneut her
#
# Audit-Stand: 2026-09-15 · statischer Vollscan vor Ausgabe als proxmox.sh
# Zielsystem: Proxmox VE / Debian
# =============================================================================

[[ ${EUID:-$(id -u)} -eq 0 ]] || {
    echo "FEHLER: Dieses Script muss als root auf dem Proxmox-Host ausgeführt werden."
    exit 1
}

command -v pveversion >/dev/null 2>&1 || {
    echo "FEHLER: Dies scheint kein Proxmox-VE-Host zu sein."
    exit 1
}

# V112: Ein Shell-Script gehört niemals nach /etc/apt/sources.list.d/.
# Falls proxmox.sh versehentlich dort gestartet wurde, kopieren wir uns zuerst
# an einen sicheren Ort und starten exakt dieselbe Version von dort neu.
PROXMOX_SELF_PATH="$(readlink -f -- "${BASH_SOURCE[0]}" 2>/dev/null || printf '%s' "${BASH_SOURCE[0]}")"
if [[ "$PROXMOX_SELF_PATH" == /etc/apt/sources.list.d/* ]]; then
    PROXMOX_SAFE_SCRIPT="/root/proxmox.sh"
    echo "HINWEIS: Installer liegt im APT-Quellverzeichnis: $PROXMOX_SELF_PATH"
    echo "         Kopiere ihn nach $PROXMOX_SAFE_SCRIPT und starte dort neu."
    install -m 0755 -- "$PROXMOX_SELF_PATH" "$PROXMOX_SAFE_SCRIPT"
    exec "$PROXMOX_SAFE_SCRIPT" "$@"
fi

