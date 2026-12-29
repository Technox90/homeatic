# ChatGPT-Handoff · Proxmox

> Datenschutz: Personenbezogene Angaben, produktive Domains, individuelle Kennzeichnungen in dieser Dokumentation wurden anonymisiert. Adressen aus 192.168.178.0/24 und example.com sind ausschließlich Dokumentationsbeispiele; vor der Ausführung durch eigene Werte ersetzen. Technische Abläufe bleiben erhalten.

Stand: 29.12.2026

Diese Datei dient als Übergabe für einen neuen Chat. Keine Passwörter, Tokens oder sonstige Secrets hier eintragen.

## Repository

- Repository: `Technox90/homeatic`
- Branch: `main`
- Master-Installer: `proxmox/proxmox.sh` (**erzeugt**, nicht direkt bearbeiten)
- Quellen: `proxmox/src/installer/` und `proxmox/src/dashboard/`, eingebettete Skripte unter `payloads/`; Aufbau in `proxmox/src/README.md`
- Version: nur `proxmox/VERSION`; danach `python3 proxmox/build.py` und Quellen + erzeugte Dateien gemeinsam committen
- Aktueller Installationskandidat: V199
- External-URL-Tool: `proxmox/tools/proxmox-external-urls`
- Auto-Updater: `proxmox/tools/proxmox-auto-updater`
- Dashboard-Modul: `proxmox/modules/dashboard.sh` (**erzeugt** aus `proxmox/src/dashboard/`)

Produktive Namen und Pfade nicht ohne ausdrücklichen Wunsch ändern.

V199: Neue RAM-Standards: Home Assistant 8 GB (fest), Paperless/Ollama 16 GB, Pi-hole 1 GB, Uptime Kuma 2 GB, Stirling PDF 4 GB, Vaultwarden 1 GB, KitchenOwl 2 GB, PVE-UPS 512 MiB; Windows weiterhin 8 GB. Speedtest Tracker und Scrutiny bleiben optional verfügbar. Host-RAM-Empfehlung 32 GB ohne Windows, 42 GB mit Windows, 64 GB+ bei intensiver KI-/VM-Last. Bestehende Gäste und gespeicherte Profilwerte werden nicht automatisch verändert; keine Löschung und kein Neustart durch diese Versionsänderung. Die 512-MiB-Untergrenze gilt ausschließlich für PVE-UPS; andere Gäste behalten ihre bisherigen Mindestwerte, KitchenOwl nun mindestens 2 GB. Die Empfehlungen beruhen auf einer erfolgreichen RAM-Anpassung im laufenden Betrieb; Spitzenlast und frische Komplettinstallation sind nicht geprüft. Alte KitchenOwl-Profilfrage wird auf neue Frage abgebildet; PVE-UPS 512M bleibt über den unveränderten Prompt editierbar, Ausgabe in MiB.

V198: `ipv6_targets` überspringt explizite Windows-OSTypes und protokolliert INFO; kein Linux-Gastbefehl auf Windows. `DOCKER_ZONE_SCRIPT` erlaubt eine root-geschützte Basisdatei plus höchstens ein Override, akzeptiert alte Basis- und kombinierte Compose-Labels und meldet CURRENT bei korrekter effektiver und laufender Zeitzone. Änderungen mit Override nur beim bekannten Paperless/Ollama-GPU-Block, inklusive Vergleich des gesamten effektiven Compose-Modells und Rollback; unbekannte Overrides bei Schreibbedarf weiterhin MANUAL. `TOOLS_REF` nachgezogen, CI führt `test_managed_update_guards.py` aus. Lokale NVIDIA-Startkorrektur ist separat, wird nicht automatisch installiert; ein erfolgreicher Dienststart im laufenden Betrieb ersetzt keinen Neustarttest.

V197: `cpu_live_iowait_percent` ergänzt CPU-Livewert aus demselben Delta; JS kombiniert nur gültige Paare (sonst Collector-Intervall). CPU + I/O im Titel, separate blaue/lila Segmente und Beschriftung, CPU-Warnung aktiv-only, neue I/O-Warnung ab 80 % für 120 s. V195-Block bleibt unverändert; `patch_dashboard_cpu_v197` installiert separaten Block. Beim Upgrade von V196 zwei Managed-Update-Läufe, da der zuerst laufende alte Helper die neue Funktion noch nicht ausführt.

V196: Leistungskachel zeigt automatisch erkannte NVIDIA-Modellnamen und ggf. Intel-CPU-Grafik im Package-Label. Lange Meldung nur als Tooltip; keine Änderung der Wattberechnung. Pin-Kette für Installation und Updates zusammen mit V196 ausgeliefert.

V195: Zukunftsdatierte Messwerte werden verlustfrei archiviert, Live-API und Zeitreihen filtern nach Serverzeit. CPU-Livewerte im 5-s-Takt, CPU-Verlauf und RAPL über monotone Messintervalle. Veraltete Werte werden eindeutig markiert; NVIDIA-DKMS-Header bei Standard-Kernel-Updates abgesichert. Archiv `metrics_clock_quarantine` enthält vollständige JSON-Zeilen. Verwaltete Migration patcht app.py/collector.py und prüft nach Dienstneustart `/api/current`. Test `proxmox/tests/test-clock-recovery.py`. Keine Gäste-Neustarts.

V194: GPU-Telemetrie aus PCI/Hwmon und NVIDIA-SMI (Nouveau-Temperatur, 0 % gültig), GPU-Zeile nur bei erkannter Hardware. `localHostPower` addiert frische NVIDIA-GPU-Leistung zu CPU-Package und DRAM; IPMI-Gesamtverbrauch nicht addieren, unbekannte/alte GPU-Werte nicht schätzen. `smart_health` trennt Lebensdauer (NVMe/validiertes Crucial-Micron-Attribut 202) und Gesundheit. `v194ManagedFrame` entfernt veraltete Theme-Warnrahmen; Fail2Ban ausschließlich anhand Schutzstatus und aktiver Sperren. Collector-Patch idempotent, keine Änderung an Logos, Einstellungen, Datenbank oder Treibern. Tests: `proxmox/tests/test-hardware-telemetry.py`, `dashboard/tests/hardware-telemetry.test.js`, Browser-Tab und Boot-Tests.

V193: `proxmox-dashboard-ping` schreibt `history` (ts + Werte je Ziel, 30 min, nach Neustart übernommen); `renderPing` zeigt alle Ziele untereinander mit Sparkline (`pingSparkV193`, eigene Skalierung je Ziel, Timeouts rot), Fallback-Verlauf im Browser. Rotation über `pingInterval` entfällt.

V192: Netzwerk-Karte über `renderNetPairV192` (zwei gleich große Werte mit Balken, CSS `#net.v192NetPair`); `netSub` enthält nur noch die Ping-Zeile.

V191: `branding-v154.js`: Web-Worker-Takt (15 s) + `visibilitychange`/`pageshow`/`resume` für Aktualisierung im Hintergrund; `metricsStaleV191` (45 s sichtbar, 180 s Hintergrund, 20 s Schonfrist). `layoutDefaultV191` ersetzt nur die alte Standard-Anordnung (CPU neben CPU-Temperatur, `chart:temperature` ausgeblendet); neues Canvas `cGuests` („Gäste online“) per `charts()`-Wrapper, immer letztes Diagramm (nicht Teil des Layout-Editors).

V190: Verlauf-Diagramme in `dashboard/branding-v154.js` (Block „V190“, ersetzt V188): `HISTORY_CHARTS` mit Titel, Symbol, Erklärung, Legenden-Namen und Skalierungsart je Canvas-ID; eigene Zeichenroutine mit dynamischem linken Rand; Einstellungen „Verlauf-Diagramme“ (localStorage `proxmoxHistoryPrefs`: icons, autoscale). Test `dashboard/tests/history-charts.test.js`.

V189: `proxmox-backup-jetzt` (systemd-run-Dienst, Anzeige endet selbst, Strg+C nur Anzeige) und `proxmox-host-backup` + Timer 01:15 (`/home/Data`, `/root/passwort`, `/etc/pve` … nach `<Speicher>/host-backup/<host>/`, 14 behalten). Bind-Mounts wie Uptime Kuma (`/home/Data/uptime-kuma`) erfasst vzdump nicht – daher Host-Backup. Statusbericht prüft Host-Backup-Alter.

V188: Temperaturdiagramme (cCpuGpu, cTemp) in `dashboard/branding-v154.js` automatisch skaliert (Min − 5 °C … Max + 5 °C), Sensoren < 10 °C ausgeblendet; Auslieferung über verwaltetes Dashboard-Update. Branding-Pin in `src/dashboard/250-branding.sh` für Neuinstallationen noch nachziehen.

V187: `proxmox-status-report` (Payload `100-status-report.py`, nur lesend, `--check` als Smoke-Test; Bewertung u. a. Backups, Guest Agent, Autostart, LXC-Disk), Info/Diagnose bietet den Bericht an. `prune_diagnose_groups_v187` begrenzt diagnose-*-Dateien je Typ auf 10. Für Fehleranalyse: Nutzer schickt `proxmox-status-report`-Ausgabe.

V186: APT-Logs/-Backups auf 10 begrenzt (`prune_keep_newest_v186`), Root-Disk-Prüfung beim Start (`root_disk_health_v186`, Warnung ab 80/90 %), `PROXMOX_MODULE_REF` = V185-Release-Commit (USV-Fix aktiv), CI lehnt Pins außerhalb von main ab.

V185: Quellen modular unter `proxmox/src/`, 45 eingebettete Skripte als eigene Dateien, zentrale `proxmox/VERSION`, Build-Check in der CI, Lint-Workflow mit ShellCheck/Pyflakes/Pin-Hinweis. Bugfix PVE-UPS-Statusausgabe (Pipe vor Python-Heredoc). Dashboard-Modul-Fix wird erst mit neuem `PROXMOX_MODULE_REF` aktiv. `PROXMOX_MODULE_REF` und `TOOLS_REF` zeigen auf den V183-Release-Commit auf main (vorher loser Commit bzw. Neben-Branch). Pins immer nur auf main-Commits setzen; `python3 proxmox/check-pins.py` prüft das.

V184: Self-Update und Update-Monitor nur aus dem neuesten GitHub-Release (nicht main), Versionskopf muss zum Tag passen, kein Downgrade. Fremdskripte über `run_remote_script_v184` erst nach Download-/Syntaxprüfung. `history.txt` entfernt, `HISTORY.md` ist die einzige Historie. Pi-hole-Standardpasswort bewusst unverändert. Pulse-Setup-Antwort wird per Umgebungsvariable geprüft (vorher stdin-Konflikt).

V183: Einzeln geprüfte QGA/NetworkManager-Befehle, keine Gast-Shell für VM-IPv6, idempotente Adressvergabe und Abbruch der VM-Konfiguration bei Timeout. IPv6-Opt-in in der normalen Installationskonfiguration, ULA für HAOS vor Erststart, LXC-Synchronisierung am Ende der Installation. Pausierte Konfigurationen bleiben pausiert.

V182: Lokales IPv6 (ULA /64) als explizites Opt-in im Wartungsmenü, Host-ID und Bridge frei wählbar; zusätzliche feste Adressen für unterstützte laufende Gäste; IPv4 und SLAAC bleiben erhalten. Docker-Healthcheck-Wartezeit 180 s, getrennte Wartungswarnungen und LVM-FD-Fix.

V181: KitchenOwl als optionale Docker-LXC-Anwendung mit mindestens 4 CPU-Kernen, 4 GB RAM und 16 GB Root-Disk, persistentem SQLite-Volume, zufälligem JWT-Schlüssel, deaktivierter offener Registrierung, Logrotation und lokalem HTTPS. ID/IP frei wählbar, Kollisionsschutz ohne Löschen bestehender Gäste. Dashboard-Link, Auto-Updater und externe URL-Auswahl mit Präfix shop integriert. Erstkonto lokal anlegen, danach externe URL aktivieren.

V180: SSD-Gesamtkapazität, belegter, verfügbarer und reservierter Speicher werden unter 950 MB in MB und ab 950 MB in GB angezeigt; dezimale Einheiten und deutsche Zahlenformatierung. Prozentwerte bleiben unverändert.

V179: Redundanten CPU-Kartenkopf vollständig entfernt; CPU- und RAM-Symbole bleiben jeweils einmal mit sauberem Abstand sichtbar. Installer-Monitor prüft zu festen 5-Minuten-Zeitpunkten; bestehende Timer werden beim verwalteten Update migriert. Der reguläre Installationszeitpunkt bleibt unverändert.

V178: Tägliche konservative Speicherwartung für laufende CTs und unterstützte Linux-VMs, Docker-Image- und Build-Cache-Bereinigung, lokaler APT-Autoclean, Journal-Vacuum, TRIM, Speicherwarnungen und HAOS-Sonderbehandlung. Externe Caches bleiben erhalten. Docker-Logrotation wird zunächst geprüft und gemeldet. CPU-/RAM-Kachel ohne doppelte Überschrift und mit eigenen Symbolen; direkte Home-Assistant-JSON-Abfragen und stabile GitHub-Releases für verwaltete Updates.

V177: CPU und RAM gleich groß nebeneinander mit separaten Balken; CPU-, Board- und SSD-Temperaturen kompakt darunter. Die bisherige RAM/SSD/Swap-Kachel zeigt die physische System-SSD mit Gesamtkapazität, belegten und direkt verfügbaren dezimalen MB, reserviertem Rest und separaten Root-/Thin-Pool-Balken. Automatische Erkennung für eindeutige Single-Disk-Root-LVM-Layouts, ohne doppelt gezählte Storage-Verzeichnisse oder NAS; bei fehlenden/mehrdeutigen Messwerten n/v. Thin-Pool-Belegung ist blockbasiert und gerundet, nicht NAND-Auslastung. Swap entfällt aus der Übersicht, Swap-Partition bleibt unverändert. Keine Änderung an Partitionen, Gästen, Branding oder Fail2Ban.

V176: Schutz-Kachel ersetzt die bisherige Speicher-Kachel: Fail2Ban-Dienst, SSH- und Proxmox-Jail, aktive IP-Sperren, Fehlversuche seit Dienststart und konfigurierte Pushover-Aktion. Der vorhandene Ping-Dienst liefert alle 10 Sekunden nur aggregierte Schutzdaten; keine IP-Adressen, Tokens oder administrativen Aktionen. Fehlende oder veraltete Daten werden als n/v angezeigt. SSD-Temperatur in der CPU-Kachel neben CPU und Board; Speicher-Kachel RAM / SSD / Swap in dieser Reihenfolge, System-SSD mit Prozent, Balken und belegten dezimalen MB (nur Root-Dateisystem, nicht local-lvm). Bestehende Fail2Ban-, SSH-, Pushover- und Branding-Konfiguration unverändert. Zentrale Zeit: Nur die IANA-Zeitzone des Proxmox-Hosts ist maßgeblich (z. B. `timedatectl set-timezone Europe/Berlin`). UPPER liest sie über `/upper/timezone.json`, konvertiert Kuma-UTC-Zeitstempel einschließlich expliziter Offsets und Sommer-/Winterzeit, und verwendet für den Aktualisierungszeitpunkt den HTTP-Date-Header. Der Timer `proxmox-timezone-sync.timer` gleicht laufende verwaltete LXCs und die UPPER-Zeitzonendatei alle 15 Minuten ab, ohne Gastneustart; Host-NTP wird geprüft, nicht erzwungen. Neue unterstützte Anwendungsinstallationen übernehmen die Host-Zeitzone. Der normale Docker-Update-Lauf gleicht bei eindeutigem Compose-Projekt die Zeitzonenparameter von Kuma, Pi-hole, Paperless, Speedtest-Tracker und Mealie ab und startet bei tatsächlicher Konfigurationsabweichung nur den betreffenden Docker-Dienst neu (ohne Image-Pull in diesem Teilschritt). Mehrdeutige Layouts werden gemeldet statt überschrieben; Konfigurationssicherung und Rücksetzversuch bei Fehlern. Datenbank-UTC bleibt unverändert. Dashboard-Warn-/USV-Zeitdarstellung nutzt die Host-Zeitzone. Bestehende VMs, nicht unterstützte App-Zeitzonen, alte USV-Sonderkonfigurationen und gestoppte Gäste sind separat zu prüfen; der Wechsel von V175 auf V176 kann einen weiteren regulären Updater-Lauf benötigen.

## Proxmox / Netzwerk

- Proxmox/nginx: `192.168.178.100`
- Home Assistant VM 101: `192.168.178.101`
- Paperless LXC 102
- Pi-hole LXC 103
- NetAlertX LXC 104
- Uptime Kuma LXC 105
- Stirling PDF LXC 106
- Speedtest Tracker LXC 107
- Scrutiny LXC 108
- PVE-UPS LXC 109
- Vaultwarden LXC 110

Home Assistant direkt:
- `http://192.168.178.101:80/`
- getestet: HTTP 200

Externer nginx läuft auf dem Proxmox-Host.

## Öffentliche Domains

Hauptdomain: `example.com`

Aktiv bzw. vorgesehen:

- `https://dash.example.com` → Dashboard
- `https://ha.example.com` → Home Assistant
- `https://paper.example.com` → Paperless
- `https://pdf.example.com` → Stirling PDF
- `https://vault.example.com` → Vaultwarden
- `https://up.example.com` → Uptime Kuma

DNS/DynDNS:
- `home.example.com` zeigt auf den Heimanschluss.
- Öffentliche Subdomains können per CNAME auf `home.example.com` zeigen.
- FRITZ!Box leitet TCP 80/443 auf den Proxmox/nginx-Host weiter.

## Aktuelles Let's-Encrypt-Zertifikat

Die manuell vorhandenen nginx-VHosts verwenden aktuell das gemeinsame Zertifikat:

```text
/etc/letsencrypt/live/example-services/fullchain.pem
/etc/letsencrypt/live/example-services/privkey.pem
```

Bekannter bisheriger SAN-Stand:

- `dash.example.com`
- `ha.example.com`
- `paper.example.com`
- `pdf.example.com`
- `vault.example.com`

Am 24.11.2026 war `up.example.com` bereits per DNS/nginx erreichbar, aber noch NICHT im Zertifikat enthalten. Fehler:

```text
curl: (60) SSL: no alternative certificate subject name matches target hostname 'up.example.com'
HTTP 000
```

Das ist ein Zertifikats-/SAN-Problem, kein Uptime-Kuma-Backendfehler.

## Sichere Reparatur für up.example.com

Bestehende SANs automatisch auslesen, `up.example.com` ergänzen und das Zertifikat `example-services` erweitern:

```bash
CERT="example-services"

mapfile -t DOMAINS < <(
  openssl x509     -in "/etc/letsencrypt/live/$CERT/fullchain.pem"     -noout -ext subjectAltName   | grep -oE 'DNS:[^, ]+'   | cut -d: -f2   | sort -u
)

ARGS=()
for d in "${DOMAINS[@]}" up.example.com; do
  ARGS+=( -d "$d" )
done

certbot certonly --nginx   --cert-name "$CERT"   --expand   "${ARGS[@]}"

nginx -t && systemctl reload nginx
```

Danach prüfen:

```bash
openssl x509   -in /etc/letsencrypt/live/example-services/fullchain.pem   -noout -ext subjectAltName

curl -sS -o /dev/null   -w "Uptime Kuma extern: HTTP %{http_code}\n"   https://up.example.com/
```

Erwartung: `up.example.com` steht in den SANs und curl liefert nicht mehr HTTP 000 wegen Zertifikatsprüfung.

Falls `certbot --nginx` meldet, dass das nginx-Plugin fehlt:

```bash
apt update
apt install -y python3-certbot-nginx
```

Danach denselben Certbot-Befehl erneut ausführen.

## Aktueller Status 24.11.2026 · Uptime-Kuma-TLS

Das Zertifikatsproblem für `https://up.example.com` ist behoben.

Installiert wurde auf dem Proxmox-Host:

```bash
apt install -y python3-certbot-nginx
```

Danach wurde das bestehende Zertifikat `example-services` erfolgreich erweitert. Certbot meldete:

```text
Successfully received certificate.
Certificate is saved at: /etc/letsencrypt/live/example-services/fullchain.pem
Key is saved at:         /etc/letsencrypt/live/example-services/privkey.pem
This certificate expires on 2027-02-22.
```

Aktueller SAN-Stand:

- `dash.example.com`
- `ha.example.com`
- `paper.example.com`
- `pdf.example.com`
- `up.example.com`
- `vault.example.com`

`nginx -t` war erfolgreich und nginx wurde neu geladen.

Damit ist der frühere Fehler

```text
SSL: no alternative certificate subject name matches target hostname 'up.example.com'
```

behoben.

Uptime-Kuma-Backend laut bestehender Installation:

```text
Proxmox/nginx 192.168.178.100:443
  -> CT 105 192.168.178.105:443
  -> Uptime Kuma 127.0.0.1:3001 im CT
```

Der nächste Prüfschritt betrifft nur noch Reverse Proxy / Backend-Antwort, falls der externe curl-Aufruf nicht sauber mit einem HTTP-Status endet.

Diagnose:

```bash
curl -vk --connect-timeout 5 --max-time 15 https://up.example.com/

curl -kI --connect-timeout 5 --max-time 15 https://192.168.178.105/

pct exec 105 -- bash -lc '
  echo "=== Listener ==="
  ss -lntp | grep -E ":(443|3001)\\b" || true
  echo
  echo "=== Kuma lokal ==="
  curl -sS -I --connect-timeout 3 --max-time 10 http://127.0.0.1:3001/ || true
'
```

## External-URL-Tool / wichtiger Migrationshinweis

Das aktuelle Repository-Tool `proxmox-external-urls` verwendet als eigenen Zertifikatsnamen:

```text
proxmox-external
```

Die bestehende produktive manuelle Installation verwendet dagegen noch:

```text
example-services
```

Nicht unüberlegt parallele nginx-VHosts mit denselben `server_name`-Werten erzeugen. Vor einer vollständigen Migration auf `proxmox-external` zuerst bestehende Dateien unter `/etc/nginx/sites-enabled/`, `/etc/nginx/conf.d/` und die aktiven Zertifikate prüfen.

Persistente External-URL-Dateien:

```text
/home/Data/proxmox-installer/external-urls/config.json
/home/Data/proxmox-installer/external-urls/dns-records.txt
/home/diagnose/external-urls/
/home/backups/external-urls/
```

CLI:

```bash
proxmox-external-urls --status
proxmox-external-urls --reapply
```

`--reapply` erst verwenden, wenn geklärt ist, dass keine doppelten nginx-VHosts zur bestehenden manuellen Konfiguration entstehen.

## Dashboard · V162

- Freigabestand mit allen V161-Funktionen: individuell konfigurierbare aktive/inaktive Browser-Tab-Titel und priorisierte Update-Hinweise.
- Logo wird bei unveränderten Einstellungen während der laufenden USV-Statusabfragen nicht erneut geladen; bewusste Branding-Aktualisierung bleibt möglich.
- V162 enthält die bisherigen Änderungen kumulativ; der bestehende automatische Update-Zeitplan und die Opt-in-Einstellungen bleiben unverändert.

## Dashboard · V161

- Browser-Tab-Anzeige in den Dashboard-Einstellungen getrennt für aktive und inaktive Tabs konfigurierbar.
- Standard: aktiv nur Name; inaktiv Name → CPU/RAM → Leistungsaufnahme. Wechsel alle 5 Sekunden, Update-Hinweise alle 3 Sekunden.
- Update-Hinweise haben optional Vorrang; Messwerte und Versionsstatus werden aus bestehenden Abfragen übernommen. Speicherung lokal pro Browser, ohne Änderungen an Logos oder Favicons.

## Dashboard · V160

- Zusammenführung der parallelen V159-Änderungen: `randMenuLogo`, mittiger Titel, Logo bis 350 × 60 px sowie zugängliche mobile Power-Icons.
- Branding-Script erhält eine stabile ID; alte Update-Marker bleiben kompatibel.
- Beide verpflichtenden CI-Prüfungen laufen bei jedem Pull Request auf main, auch bei reinen Dokumentationsänderungen.
- Lokale Logo- und Favicon-Dateien bleiben unverändert.

## Dashboard · V159

- Aktive Branding-IDs und CSS-Klassen ohne Versionssuffix; das Logo verwendet `randMenuLogo`.
- Konfigurierter Dashboard-Titel wird auf Desktop und Mobilgeräten mittig angezeigt.
- Manueller und automatischer Updatepfad verwenden dieselben Branding-Quellen; lokale Logos/Favicons bleiben unverändert.

## Dashboard · V154 Feinschliff

- Linker Hamburger-/Logo-Menübutton bleibt funktional identisch zu V153.
- Logo wird größer dargestellt.
- Sichtbarer Rahmen und permanenter Button-Hintergrund sind entfernt.
- Grundzustand transparent; nur dezenter Hover-/Focus-Effekt bleibt.
- Desktop: Logo bis ca. 230×38 px.
- Mobile/Tablet-Größen ebenfalls vergrößert.
- Logo/Favicon bleiben updategeschützt.

## Dashboard · V153 Toolbar

Produktives Soll-Layout:

```text
LINKS                     MITTE                       RECHTS
[ ☰ + Logo ]              [ LIVE ] [ USV Online ]   [ Neustart ] [ Herunterfahren ]
```

- Kein separater „Menü“-Button mehr.
- Hamburger und `logo.png` bilden zusammen einen Button.
- Dieser Button toggelt das Seitenmenü auf/zu.
- Bei leerem/transparentem Logo wird `logo_text` als Fallback angezeigt.
- Das Logo bleibt immer in der festen Toolbar sichtbar.
- Seitenmenü-Kopf und zusätzliches X sind ausgeblendet.
- SideNav/Overlay beginnen unterhalb der Toolbar, damit der Logo-Menübutton bedienbar bleibt.
- Frontend: `dashboard/branding-v153.css` und `dashboard/branding-v153.js`.

## Dashboard · V152 Updatepfad

Seit V152 wird ein bereits vollständiges Dashboard bei einem normalen Update nicht mehr auf die V139-Basis zurückgesetzt.

Erkennung:
- `prepare_dashboard_update_mode_v152`
- `dashboard_has_current_state_v152`
- `DASHBOARD_FAST_UPDATE_V152=1` bei vollständigem aktuellem Stand

Fast-Update:
- bestehende `app.py`, `index.html`, `collector.py` bleiben erhalten,
- historische Patches V42–V81 werden übersprungen,
- aktuelle Branding-/Konfigurations-/TLS-/Link-/Validierungslogik läuft weiter,
- Logo/Favicon bleiben geschützt.

Bootstrap:
- nur bei Erstinstallation,
- bewusstem Dashboard-Neuaufbau,
- oder wenn Pflichtmarker eines aktuellen Dashboards fehlen.

## Dashboard · V151 generisch / Update-Schutz

V151 ersetzt das persönliche V150-Branding durch eine vollständig generische Lösung.

### Serverpfade

```text
/opt/dashboard/static/assets/logo.png
/opt/dashboard/static/assets/favicon.png
```

### Repository

```text
dashboard/branding-v154.css
dashboard/branding-v154.js
dashboard/assets/logo.png
dashboard/assets/favicon.png
```

Die beiden Repository-PNGs sind neutrale, vollständig transparente Platzhalter.

### Harte Update-Regel

Bei einem normalen Dashboard-Update dürfen `logo.png` und `favicon.png` niemals:

- aus GitHub neu geladen,
- überschrieben,
- ersetzt,
- gelöscht,
- auf Standard zurückgesetzt werden.

Nur CSS/JavaScript des Brandings wird aktualisiert.

Erst-/Neuinstallationen legen die neutralen Platzhalter ausschließlich an, wenn die jeweilige Zieldatei fehlt.

### Migration V150 → V151

Falls auf einer bestehenden Installation noch Legacy-Dateien mit alten persönlichen Namen vorhanden sind und die generischen Dateien fehlen, werden die vorhandenen Bildbytes einmalig auf `logo.png` bzw. `favicon.png` kopiert. Es findet kein Bildaustausch statt.

### Branding-Einstellungen

Normales Update:
- vorhandener Webseitenname bleibt erhalten,
- vorhandener Logo-Text bleibt erhalten,
- vorhandener Logo-Stil bleibt erhalten,
- vorhandenes Custom-Favicon / `favicon_url` bleibt erhalten,
- keine Branding-Rückfragen.

Erst-/Neuinstallation:
- Webseitenname wird abgefragt,
- Fallback-Logo-Text wird abgefragt,
- Fallback-Stil wird abgefragt.

Generische Defaults:

```text
PVE Hardware Monitor
PROXMOX
neon
```

Ist `logo.png` leer/transparent oder nicht vorhanden, zeigt das Menü automatisch den Text-Fallback.

Die obere Bedienleiste bleibt sticky:

- Menü
- LIVE
- USV Online
- Neustart
- Herunterfahren

Dashboard-Ansichten:
- Boot Sequence
- Live Pulse
- Telemetry Flow
- Glass Motion
- Status Control

Tool:

```text
/usr/local/sbin/proxmox-dashboard-views
```

### Dokumentation

Aktuelle Bedien-/Installationsdokumentation:

```text
README.md
proxmox/README.md
```

Vollständige nachvollziehbare History:

```text
proxmox/HISTORY.md
```

Neue Versionen müssen immer oben dokumentiert werden.

## Grundregeln für weitere Änderungen

1. Vor Änderungen an nginx immer `nginx -t`.
2. Vor Ersetzen produktiver Dateien Backup anlegen.
3. Keine Secrets in GitHub committen.
4. Bestehende produktive Namen und Pfade beibehalten.
5. GitHub-`main` ist die kanonische Quelle des Installers.
6. Neue Änderungen mit `bash -n` bzw. passenden Syntax-/CI-Tests prüfen.
7. Bei externen URLs DNS, Zertifikat, nginx-VHost und Backend getrennt testen.
8. Proxmox selbst bleibt nativ auf Port 8006 und soll nicht unnötig extern publiziert werden.

## Startprompt für einen neuen Chat

Kopiere ab hier in einen neuen Chat:

```text
Wir arbeiten am Proxmox-Projekt im GitHub-Repository Technox90/homeatic auf Branch main.

Bitte lies zuerst pro­xmox/CHATGPT-HANDOFF.md und verwende diese Datei als aktuellen technischen Stand. Prüfe danach den aktuellen Stand von pro­xmox/proxmox.sh, pro­xmox/HISTORY.md, pro­xmox/README.md und bei Bedarf pro­xmox/tools/proxmox-external-urls.

Wichtig:
- Produktive Namen und Pfade nicht eigenmächtig ändern.
- Keine Secrets ins Repository schreiben.
- Änderungen zuerst technisch prüfen und anschließend sauber in GitHub dokumentieren.
- nginx-Konfiguration nur so ändern, dass bestehende funktionierende Dienste nicht kaputtgehen.
- Aktuelle Hauptdomain ist example.com.
- Uptime Kuma soll extern über https://up.example.com erreichbar sein.
- Das produktive Sammelzertifikat heißt derzeit example-services.
- Dashboard V151 ist generisch; eigene Bilder liegen nur lokal als logo.png/favicon.png und werden bei Updates niemals überschrieben.
- Erst-/Neuinstallationen erhalten nur bei fehlenden Dateien neutrale transparente Platzhalter.
- Die obere Leiste bleibt sticky: Menü · LIVE · USV Online · Neustart · Herunterfahren.

Setze die Arbeit auf Basis des aktuellen GitHub-Stands fort.
```

## V163 · UPPER

- UPPER: eigenständige Statusseite unter `/upper/`, Dateien in `/var/www/upper/`, Logo/Favicon bleiben bei Updates erhalten; Copyright und GitHub-Link, interaktive Ping-Diagramme mit Maus, Touch und Tastatur.
- Originale Kuma-Statusseiten bleiben unverändert. Opt-in-Updates migrieren alte Installationen; Nginx-Prüfung mit Rücksicherung.
- Dashboard: SVG-Symbole für Neustart und Herunterfahren. Uptime Kuma: Datenbank-Besitzrechte nicht rekursiv zurücksetzen, Health- und HTTP-Prüfung nach Updates.

## V164

- Dashboard unter `/opt/dashboard/`; persönliche Dateien bleiben unter `static/assets/` erhalten.
- Neutrale Proxmox-Werkzeuge und lokale CA-Dateinamen; UPPER bleibt unabhängig unter `/var/www/upper/`.
- Boot-Animation übernimmt exakt den gespeicherten Dashboard-Namen, ohne zusätzliches Präfix.
- Bestehende Installationen erfordern eine einmalige, gesicherte Layout-Migration. Bestehende CA-Schlüssel, Zertifikate, Datenbanken und Gastdaten bleiben erhalten.

Für bestehende Hosts zuerst die dokumentierte Layout-Migration ausführen. Zertifikatsnamen des Bestands nicht ändern.

## V165

- Ladeanimation: führendes Wort „Dashboard“ wird ausschließlich im Ladebildschirm entfernt (z. B. `Dashboard EXAMPLE` → `EXAMPLE`). Gespeicherter Name, Seitentitel, Tab-Titel und Branding bleiben unverändert.

## V166

- Ausschließlich lokale Host-Leistungsdaten: IPMI/DCMI hat Vorrang; andernfalls CPU-Package (oder vorhandener CPU-Teilbereich) plus separater Intel-RAPL-DRAM-Wert. Cores/Uncore nicht doppelt zählen. GPU separat ausweisen, wenn ihre Unabhängigkeit vom CPU-Messbereich nicht nachgewiesen ist; ohne CPU/DRAM kann GPU als Teilleistung angezeigt werden.
- Teilleistung wird in Kachel und Browser-Tab ausdrücklich gekennzeichnet. Fehlende Werte werden nicht geschätzt. Keine Smart-Home-, MQTT- oder externen Strommesser; USV/Pi-hole bleiben getrennt.

## V167

- Netzwerk- und Datenträger-Übertragungsraten in dezimalen B/s, kB/s, MB/s, GB/s bzw. TB/s (Faktor 1000), einschließlich Diagrammachsen. Automatische Skalierung; Rohdaten, Speichergrößen und RAM-Einheiten unverändert.

## V168

- Browser-Tab: Leistungsanzeige einheitlich als `Leistung 19,60 W` statt `Teil 19,60 W`; Messwertberechnung und Kennzeichnung der Teilleistung im Dashboard bleiben unverändert.

## V169

- Seitenmenü: Nur die Diensteliste mit Kategorien scrollt. Einstellungen und GitHub bleiben mit einer durchgehenden Trennlinie am unteren Rand sichtbar, auf Desktop und Mobilgeräten. Bestehende Links und Kategorien bleiben unverändert.

## V170

- UPPER: Slug-Eingabemaske nur auf der Startseite bzw. bei fehlgeschlagener erstmaliger Auswahl. Nach erfolgreichem Laden wird das Formular vollständig ausgeblendet und bleibt auch bei späteren Abruffehlern verborgen. Andere Statusseiten über `/upper/` oder direkte Slug-URL öffnen. Normale Browser-Zurück-Navigation möglich; keine Änderung an API, Monitoren, Logo oder Favicon.

## V171

- Dashboard: Sanfter Update-Klingelton (2,5 Sekunden, standardmäßig 50 %, auch für bestehende Browser), einmal pro neuer verfügbarer Version. Klang, Lautstärke, Aktivierung und Testton in den Einstellungen. Browser-Audiofreigabe bei erster Interaktion. Update-Hinweise verwenden die numerisch neueste Version auf GitHub main statt einer Zwischenversion; direkte Aktualisierung durch den bestehenden Managed-Updater.

## V172

- Einstellungen: gemeinsame viewport-begrenzte Dialoghöhe, feste Reiter, scrollbarer Inhalt und erreichbare Aktionsleiste; mobile Reiter horizontal scrollbar. Zehn lokal synthetisierte Benachrichtigungsklänge, 1-%-Lautstärkeschritte, einzeilige Prozentanzeige, keine überlappenden Testtöne, temporärer Teststatus. Update-Hinweis nur bei tatsächlich neuer Version; bestehende Klang-IDs und Einstellungen bleiben erhalten.

## V173

- Modern Chime mit 100 % als neuer Standard; gespeicherte Einstellungen bleiben erhalten. Eigener Update-Reiter mit Versionsstatus, Zeitpunkt der Host-Prüfung, beobachteter lokaler Versionshistorie, Diagnose, GitHub-Verlauf und erneutem Statusabruf. Update-Badge am Menü, Ruhezeiten (optional), Export/Import der Browser-Ton- und Tab-Einstellungen, erneuter Abruf bei Wiederverbindung. Keine privilegierten Host-Aktionen aus dem Browser.

## V174

- Kompakte CPU-, Speicher-, VM/LXC- und Pi-hole-Kacheln, farbige Messwerte mit Goldorange und fließenden Übergängen, SVG-Symbole und Warnrahmen. Systemstatus, browserlokale Warnhistorie und System Alert (75 %), Schlummermodus 5/10/30/60 Minuten oder dauerhaft mit Countdown, blauem Endabschnitt und animierten Z. Netzwerk-Ping-Anzeige liest optional die Host-Messdatei; Host-Sampler separat aktivieren. Keine Änderungen an Logos oder DNS.

## V175

- Fortschrittsbalken für CPU, RAM/Swap, Speicher, VM/LXC, Pi-hole, Netzwerk und USV; Leistungs-Mini-Verlauf aus tatsächlich beobachteten Messwerten. Dezimale Speichergrößen, deutsche Prozentwerte und Schutz vor alten Live-Renderern. Netzwerk-Maxima frei konfigurierbar (0 = Balken aus), Ping-Dienst bei Dashboard-Installation und verwalteten Updates. Bestehende Logos und Einstellungen bleiben erhalten.
