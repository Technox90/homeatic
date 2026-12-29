# Proxmox Master Installer

Modularer Komplett-Installer für Proxmox VE.

## Aktueller Stand

**Installationskandidat: V199 · 29.12.2026**

## Installationsempfehlung (Host-RAM)

| Konfiguration | Empfohlener Mindest-RAM |
|---|---:|
| Proxmox mit Linux-Diensten und Home Assistant, ohne Windows-VM | 32 GB |
| Zusätzlich mit Windows-VM | 42 GB |
| Weitere VMs oder intensive KI-Nutzung | 64 GB oder mehr empfohlen |

Die Werte sind Planungsempfehlungen, keine Installationssperren oder Garantie bei gleichzeitiger Spitzenlast. LXC-RAM-Limits sind keine vollständigen physischen Reservierungen. VM-RAM, Host-Reserve, zusätzliche Dienste und gleichzeitig geladene Ollama-Modelle berücksichtigen. Alle Gastwerte sind anpassbar.

## V199 · RAM-Standards und Installationsempfehlung

- Neue RAM-Standards: Home Assistant 8 GB (fest), Paperless/Ollama 16 GB, Pi-hole 1 GB, Uptime Kuma 2 GB, Stirling PDF 4 GB, Vaultwarden 1 GB, KitchenOwl 2 GB, PVE-UPS 512 MiB; Windows weiterhin 8 GB. Speedtest Tracker und Scrutiny bleiben optional verfügbar.
- Bestehende Gäste und gespeicherte Profilwerte werden nicht automatisch verändert; keine Löschung und kein Neustart durch diese Versionsänderung. Die 512-MiB-Untergrenze gilt ausschließlich für PVE-UPS; andere Gäste behalten ihre bisherigen Mindestwerte, KitchenOwl nun mindestens 2 GB. Die Empfehlungen beruhen auf einer erfolgreichen RAM-Anpassung im laufenden Betrieb; Spitzenlast und frische Komplettinstallation sind nicht geprüft.
- Installer-Info, Installationszusammenfassung und Dokumentation zeigen die neuen Empfehlungen; PVE-UPS-Zusammenfassung zeigt MiB statt auf 0 GB abgerundet.

## V198 · Windows-IPv6 und Paperless-GPU-Zeitzonenabgleich

- Windows-VMs mit explizitem Windows-OSType werden von der Linux-spezifischen lokalen ULA-Synchronisierung ausgenommen; ein fehlender QEMU Guest Agent löst dafür keine unnötige manuelle IPv6-Warnung aus. Windows-Adressen werden separat verwaltet; Linux-Gäste, IPv4, Gateway und DNS bleiben unverändert.
- Der zentrale Docker-Zeitzonenabgleich berücksichtigt eine eindeutig identifizierte, root-geschützte Compose-Basisdatei mit höchstens einem Override. Stimmen Soll- und Laufzeitwerte überein, bleibt der Stack unverändert. Basisdatei- und kombinierte Compose-Labels werden akzeptiert.
- Bei einer notwendigen Zeitzonenänderung darf ausschließlich der bekannte GPU-Override von Paperless/Ollama vorhanden sein; das effektive Compose-Modell muss bis auf die vorgesehenen Zeitzonenwerte unverändert bleiben. Nur der betroffene Dienst kann neu erstellt werden, kein Pull und keine Änderung am GPU-Override. Unbekannte Overrides werden bei Schreibbedarf weiterhin abgelehnt.
- NVIDIA: bestehende lokale GPU-Startdienste und Gerätezuordnungen bleiben unverändert; eine separate lokale Startkorrektur mit Wiederholungsversuchen wurde im laufenden Betrieb geprüft, der Kaltstarttest steht noch aus. Keine automatische Treiberinstallation, kein Host-Neustart.
- Auslieferung: `TOOLS_REF` zeigt auf den Commit mit dem korrigierten Managed-Updater; beim normalen Update mit aktivierter Installer-Option werden die Werkzeuge vor IPv6- und Docker-Prüfungen aktualisiert. Regressionstests: `proxmox/tests/test_managed_update_guards.py` (Windows/Linux, GPU-Override, unbekannte Overrides, unveränderte Konfiguration).

## V197 · CPU-Last und I/O-Wartezeit

- CPU-Kachel und Browser-Tab zeigen CPU + I/O-Wartezeit bei gemeinsamem Messintervall, mit blau/violett geteiltem Balken. Aktive CPU und I/O bleiben getrennt messbar; CPU-Warnung basiert weiterhin auf aktiver CPU.
- Live-Paar per gemeinsamem /proc/stat-Intervall; bei alter API, erster Messung oder ungültigen Deltas wird das zusammengehörige Collector-Paar verwendet. Keine Mischung von Live-CPU und historischem I/O.
- I/O-Warnung separat ab 80 % über 120 s; bestehende CPU-Warnschwelle bleibt unverändert. Verlauf bleibt getrennt.
- Einmalige Migration V196 → V197: Bei einem älteren laufenden Managed-Updater zuerst die neuen Update-Werkzeuge und die Oberfläche installieren, anschließend denselben Managed-Updater erneut ausführen, um das neue API-Modul zu installieren und zu prüfen. Der erste Lauf zeigt konsistente Collector-Werte. Bei aktivierten verwalteten Installer-/Dashboard-Updates: `flock -n /run/proxmox-auto-updater.lock bash -c "/usr/local/sbin/proxmox-managed-updates && /usr/local/sbin/proxmox-managed-updates"`. Kein Host-Neustart.

## V196 · Leistungskachel mit GPU-Modell

- Automatische Modellbezeichnungen für separat gemessene NVIDIA-Karten und erkannte Intel-CPU-Grafik; kein dauerhaft sichtbarer Hinweis „GPU (1 von 2)“ oder langer Teilmessungstext.
- Titel „Gemessene Leistung“ bzw. „Gesamtleistung“ (IPMI/DCMI). Messumfang als Tooltip; keine zusätzlichen Schätzwerte oder Doppelzählung.
- Verwaltetes Update und Erstinstallation verwenden die aktualisierten, festgepinnten Dateien. Keine Änderung an Gäste-Konfiguration, Treibern, Logos, Einstellungen oder vorhandener Messhistorie.
- Regression: GPU-Identifikation, Browser-Tab, Hardware-Telemetrie, Ping-Verlauf und bestehende Update-/Uhrzeit-Tests.

## V195 · Uhrzeitkorrektur und Live-Messdaten

- Der Collector verschiebt Zeilen mit einem Zeitstempel in der Zukunft innerhalb einer SQLite-Transaktion in `metrics_clock_quarantine` (vollständige ursprüngliche Zeile als JSON). Es wird keine reguläre Messhistorie gelöscht; falsch datierte Zeilen erscheinen nicht wieder, wenn die Uhr sie erreicht.
- `/api/current` und `/api/history` beachten die aktuelle Serverzeit. Die API liefert `server_ts`, `age_s`, `fresh` und optional `cpu_live_percent`. Browser verwenden das Datenalter, nicht den Zeitpunkt der HTTP-Antwort; aktuelle CPU-Abfrage alle fünf Sekunden. Collector und Verlaufsdaten behalten den 15-s-Takt; CPU- und RAPL-Differenzen nutzen monotone Zeit und Boot-ID.
- Verwaltetes Update patcht vorhandenes app.py und collector.py gezielt und sichert Programmdateien. Es startet nur Collector und Web-API neu, die Gäste bleiben unberührt. Erfolg erst bei frischer lokaler API. V194-Updater gegebenenfalls zweimal ausführen, da er zunächst seine eigene Version ersetzt.
- Für bereits registriertes NVIDIA-DKMS auf dem Standard-Kernel installiert der Host-APT-Updater bei Bedarf das Header-Metapaket ohne Paketentfernung. Er warnt, wenn das NVIDIA-Modul zum neuen Kernel fehlt. Kein automatischer Treiberwechsel, Kernelwechsel oder Host-Neustart. Bei abweichendem Kernel-Zweig passendes Header-Metapaket manuell prüfen.
- Tests: simulierte 47-minütige Uhrzeitkorrektur, Archivierung, Zeitfilter, CPU-Differenzen, Patch-Idempotenz und vorhandene GPU-/SMART-/Browser-Regressionen.

## V194 · GPU-Telemetrie und SMART-Gesundheit

- Bei erkannter Grafikhardware erscheint unter der CPU-Temperatur die GPU-Temperatur. Rechts daneben steht die GPU-Auslastung groß mit eigenem Balken. Ohne GPU bleibt die Karte unverändert. Fehlende Messwerte werden als n/v angezeigt, gemessene 0 % bleiben gültig.
- Nouveau-Temperatur wird im vorhandenen CPU/GPU/SSD-Verlauf aufgenommen. NVIDIA-SMI und AMD bleiben unterstützt; vorhandene Lüfter-, VRAM- und Leistungswerte und Treiberinformationen erscheinen im Tooltip. Kein automatischer Grafiktreiberwechsel und keine Änderung von PCI-Passthrough.
- SMART-Gesundheit und SSD-Lebensdauer werden getrennt von der Speicherbelegung angezeigt; bei bestätigter Kapazitätswarnung bleibt die Warnfarbe aktiv. Unterstützte Lebensdauerwerte: NVMe und eindeutig validiertes Crucial/Micron-Attribut 202.
- Fail2Ban-Rahmen werden ausschließlich anhand der Schutzdaten bewertet: Grün bei vollständigem Schutz ohne aktive Sperre, Gelb bei aktiven Sperren, Rot bei bestätigtem Ausfall oder unvollständigem Schutz und neutral bei unbekanntem Status. Historische Fehlversuche oder die Root-Belegung lösen keinen roten Schutzrahmen aus. Der SMART-Abruf enthält die Geräteidentifikation zur sicheren Herstellerzuordnung.
- Leistungskachel und Browser-Tab addieren die frische, separat erfasste NVIDIA-GPU-Leistung zum CPU-Package und DRAM (Teilmessung). CPU-Kerne/Uncore werden nicht zusätzlich zum Package gezählt. Liegt eine IPMI/DCMI-Gesamtmessung vor, bleibt sie unverändert. GPU-Watt werden separat angezeigt; unklare oder alte GPU-Messwerte werden nicht addiert. Der 15-Minuten-Verlauf trennt Messungen unterschiedlicher Sensor-Kombinationen.
- Installer und verwaltetes Dashboard-Update patchen den vorhandenen Collector gezielt, prüfen die Syntax und sichern die Originaldateien. Logos, Favicon, Einstellungen und Messhistorie werden nicht ersetzt.
- Nach dem ersten Update von einem älteren Updater gegebenenfalls das verwaltete Update erneut ausführen, damit das neu installierte Updater-Werkzeug auch den bestehenden Collector aktualisiert.
- Download-Pins werden im PR am getesteten Merge-Stand und vor Veröffentlichung weiterhin streng auf main geprüft. Für neue Pins den PR mit Merge-Commit übernehmen (kein Squash/Rebase), damit die gepinnten Commits dauerhaft erreichbar bleiben.
- Regressionstests: `python3 proxmox/tests/test-hardware-telemetry.py`, `node dashboard/tests/hardware-telemetry.test.js` sowie die vorhandenen Dashboard- und Ping-Tests.

## V193 · Ping-Ziele untereinander mit Verlaufsgraph

- Netzwerk-Karte: Google, Quad9 und Cloudflare stehen untereinander statt abwechselnd, jeweils mit aktuellem Wert (Ampelfarbe) und einem automatisch skalierten Verlaufsgraphen der letzten 30 Minuten; Timeouts als rote Markierung. Beim Überfahren: Ø, Min, Max und Anzahl Timeouts.
- Der Dashboard-Ping-Dienst (`proxmox-dashboard-ping`) liefert dafür zusätzlich einen 30-Minuten-Verlauf (alle 10 s) und übernimmt ihn nach Neustart/Update. Ohne Verlauf vom Server schreibt das Dashboard ihn im Browser mit. Auslieferung über das verwaltete Dashboard-Update; Test `proxmox/tests/test-ping-history.py`.

## V192 · Netzwerk-Karte: Download und Upload gleich groß

- Dashboard-Karte „Netzwerk“: Download und Upload stehen gleich groß nebeneinander, jeweils mit Beschriftung und eigenem Auslastungsbalken (Download grün, Upload blau); lange Werte (z. B. in Mbit/s) werden etwas kleiner dargestellt, damit sie passen. Die Ping-Zeile bleibt darunter. Auslieferung über das verwaltete Dashboard-Update.

## V191 · Dashboard aktuell im Hintergrund-Tab, neue Diagramm-Anordnung, „Gäste online“

- Keine falsche Meldung „Messdaten veraltet“ mehr in inaktiven Tabs: Browser drosseln Zeitgeber in Hintergrund-Tabs (Chrome nach 5 Minuten auf 1x pro Minute). Ein Web-Worker gibt jetzt alle 15 s den Takt für die Aktualisierung vor, auch im Hintergrund; bei Rückkehr in den Tab wird sofort neu geladen. Als veraltet gelten Daten erst nach 45 s (sichtbarer Tab) bzw. 3 Minuten (Hintergrund), mit 20 s Schonfrist nach der Rückkehr.
- Neue Standard-Anordnung im Verlauf: „CPU-Auslastung & I/O-Wartezeit“ und „CPU-, GPU- & SSD-Temperatur“ nebeneinander, „Mainboard-Temperaturen“ ausgeblendet (über den Layout-Editor wieder einblendbar). Ein selbst gespeichertes Layout bleibt unverändert.
- Neues Diagramm „Gäste online“ am Ende: laufende VMs/LXC im Vergleich zu allen Gästen – zeigt, wann und wie lange ein Gast gestoppt oder ausgefallen war.

## V190 · Verlauf-Diagramme verständlich, ohne Dopplungen und passend skaliert

- Klare Titel und Legenden: „CPU-Auslastung & I/O-Wartezeit“, „Arbeitsspeicher & Systemlaufwerk“, „Stromverbrauch“ (Gesamtserver (IPMI), CPU gesamt, CPU-Kerne, Arbeitsspeicher), „Netzwerk-Durchsatz“ (Empfangen/Gesendet), „Datenträger-Durchsatz“, „Systemlast (Load Average)“ (Ø 1/5/15 Minuten), „Mainboard-Temperaturen“ und „CPU-, GPU- & SSD-Temperatur“.
- Symbole an jedem Diagrammtitel; beim Überfahren (oder per Tastatur-Fokus) erscheint eine Erklärung, was das Diagramm zeigt und wie man es liest. In den Dashboard-Einstellungen unter „Verlauf-Diagramme“ abschaltbar (pro Browser).
- Keine Dopplungen: Die CPU-Temperatur erscheint nur noch im Diagramm „CPU-, GPU- & SSD-Temperatur“ (bleibt im Mainboard-Diagramm, falls jenes ausgeblendet ist). Quellen ohne Messwert (Temperatur < 10 °C, 0 W, nie gemeldet) werden weder gezeichnet noch gelistet.
- Anwendungsspezifische Skalierung: Temperatur Min − 5 °C bis Max + 5 °C; Prozent Min − 5 bis Max + 5 (begrenzt auf 0–100 %); Watt Min − 5 bis Max + 5 W (ab 0); Datenraten 0 bis Spitze + 10 %; Systemlast 0 bis Spitze + 0,5. Achsenwerte auf runde Schritte (1/2/2,5/5/10), Linien bleiben im Diagrammbereich. Automatische Skalierung in den Einstellungen abschaltbar.
- Achsenbeschriftung wird nicht mehr abgeschnitten (z. B. „100 MB/s“, „3,75 GB/s“): Der linke Rand passt sich der breitesten Beschriftung an.
- Test `dashboard/tests/history-charts.test.js` ersetzt den V188-Test. Auslieferung über das verwaltete Dashboard-Update.

## V189 · Backup sofort mit selbstbeendender Anzeige und nächtliches Host-Backup

- Neuer Befehl `proxmox-backup-jetzt [VMID …]`: startet sofort ein Backup (Host-Daten + alle oder gewählte Gäste) auf den Speicher des Backup-Jobs, zeigt den Fortschritt live und **beendet sich selbst**, sobald das Backup fertig ist, mit Zusammenfassung (Exit 1 bei Fehlern). Strg+C oder getrennte SSH-Verbindung beenden nur die Anzeige; ein erneuter Aufruf zeigt ein laufendes Backup wieder an statt ein zweites zu starten.
- Neues Host-Backup `proxmox-host-backup` mit Timer täglich 01:15 (vor dem Gäste-Backup): sichert, was vzdump nicht erfasst – `/home/Data` (u. a. Uptime-Kuma-Daten als Bind-Mount, Setup-Profile, lokale CA), `/root/passwort`, `/etc/pve`, Netzwerk-/APT-/systemd-Konfiguration und `/usr/local/sbin` – als tar.zst unter `<Backup-Speicher>/host-backup/<host>/`; 14 neueste bleiben. Ohne Backup-Job wird nichts getan.
- Statusbericht prüft das Alter des letzten Host-Backups und kürzt lange Fehlermeldungen in der Backup-Liste.

```bash
proxmox-backup-jetzt            # alles sofort sichern, Anzeige endet von selbst
proxmox-backup-jetzt 101 110    # nur bestimmte Gäste
proxmox-host-backup             # nur Host-Daten
```

Hinweis: Das Host-Backup enthält die Passwortdateien unverschlüsselt (Dateirechte 0600) und liegt auf dem NAS-Speicher des Backup-Jobs. Zugriff auf diese Freigabe entsprechend einschränken.

## V188 · Automatische Skalierung der Temperaturdiagramme

- Dashboard-Diagramme „CPU / GPU Temperatur“ und „Temperaturen“ skalieren automatisch: niedrigster sichtbarer Wert − 5 °C bis höchster Wert + 5 °C (z. B. 25–50 °C → Achse 20–55 °C) statt fest 0–110 °C.
- Sensoren, die im angezeigten Zeitraum nie mindestens 10 °C melden (z. B. nicht vorhandene GPU mit 0 °C), werden weder gezeichnet noch in der Legende gelistet. Einzelne Aussetzer unter 10 °C werden übersprungen. Farben der übrigen Sensoren bleiben gleich.
- Auslieferung über `dashboard/branding-v154.js` und das verwaltete Dashboard-Update (`proxmox-managed-updates`, Option „Dashboard · verwaltete Oberfläche“). Test: `dashboard/tests/temp-scale.test.js`. `check-pins.py` überwacht zusätzlich den Branding-Pin für Neuinstallationen.

## V187 · Statusbericht-Werkzeug und Begrenzung aller Diagnose-Logs

- Neuer Befehl `proxmox-status-report` (auch über Hauptmenü → Info / Diagnose): nur lesender Bericht zu System, Storage, Gästen (RAM, LXC-Disk, Autostart, QEMU Guest Agent), geplanten Backup-Jobs und letzten Backups, fehlgeschlagenen Diensten, Timern, Dashboard, Installer-Update, ausstehenden Paket-Updates und Journal-Fehlern, mit Bewertung am Ende. Keine Passwörter/Tokens. Gespeichert unter `/home/diagnose/proxmox-status-*.txt` (10 neueste bleiben). `--check` liefert Exit-Code 1 bei Warnungen und dient als Smoke-Test.
- Diagnose-Dateien `diagnose-<typ>-TT-MM-HH-MM[-N].txt` (Dashboard-Patches, PVE-UPS usw.) werden beim Start je Typ auf die 10 neuesten begrenzt; andere Dateien und Ordner bleiben unberührt.
- Offline-Tests für Statusbericht (nachgebaute pvesh/qm/systemctl) und Diagnose-Begrenzung.

```bash
proxmox-status-report          # Bericht anzeigen und speichern
proxmox-status-report --check  # Exit-Code 1 bei Warnungen (Smoke-Test)
```

## V186 · Log-Begrenzung, Root-Disk-Prüfung und aktiver USV-Fix

- Jeder Installer-Start legte ein neues `apt-no-subscription-…log` und ein APT-Backup an; jetzt bleiben jeweils nur die 10 neuesten erhalten (`prune_keep_newest_v186`, löscht nur Einträge mit festem Präfix im jeweiligen Ordner).
- Root-Disk-Prüfung beim Start: Belegung und freier Platz werden angezeigt; ab 80 % Warnung, ab 90 % kritisch, jeweils mit den größten Verbrauchern auf der Root-Disk (Image-Cache, local, Backups, Downloads, Logs). Nur Hinweis, kein Abbruch, keine automatische Löschung.
- `PROXMOX_MODULE_REF` auf den V185-Release-Commit gesetzt: Der Fix für die USV-Leistungsausgabe im Dashboard-Modul ist damit aktiv. Die CI lehnt Pins ab, die nicht auf main liegen.

## V185 · Modulare Quellen, ausgelagerte Skripte und PVE-UPS-Fixes

- Installer und Dashboard-Modul werden aus kleinen Quellmodulen unter `proxmox/src/` erzeugt (`python3 proxmox/build.py`). Ausgeliefert wird weiterhin genau eine Datei; Self-Update, Schnellinstallation, Releases und gepinnte Module bleiben unverändert. Der Umbau-Commit ist byte-identisch zum vorherigen Stand.
- 45 eingebettete Bash- und Python-Skripte (rund 30.000 Zeilen, u. a. OpenRGB-Manager, Dashboard-Patches, Pi-hole-Tools, PVE-UPS-Report) liegen als eigene Dateien unter `src/*/payloads/` und werden einzeln geprüft (bash -n, py_compile, ShellCheck, Pyflakes).
- Versionsnummer nur noch in `proxmox/VERSION`; der Build setzt sie an allen Stellen ein. CI prüft, dass Quellen und erzeugte Dateien übereinstimmen.
- Bugfix PVE-UPS: Abschließende Statusausgabe des Konfigurations-/Report-Skripts bekam wegen Pipe vor einem Python-Heredoc keine Daten und brach am Ende mit Fehler ab; Daten jetzt per Umgebungsvariable. Gleicher Fix für die USV-Leistungsausgabe im Dashboard-Modul (aktiv nach dem nächsten Dashboard-Pin-Update).
- Ausfallrisiko behoben: Der Pin des Dashboard-Moduls zeigte auf einen Commit, der in keinem Branch mehr enthalten war (GitHub kann solche Commits jederzeit löschen; Neuinstallationen wären dann abgebrochen), der Tools-Pin nur auf einen Neben-Branch. Beide zeigen jetzt auf den inhaltsgleichen V183-Release-Commit auf main. `check-pins.py` meldet solche Pins künftig als Fehler.
- Neuer Lint-Workflow (ShellCheck auf Quellmodulen, Pyflakes, Hinweis auf veraltete Commit-Pins über `proxmox/check-pins.py`), nicht Teil des Release-Gates.

**Für Änderungen gilt ab jetzt:** nur Dateien unter `proxmox/src/` bearbeiten, dann `python3 proxmox/build.py` und beides committen. Details: [src/README.md](src/README.md).

## V184 · Release-basiertes Self-Update und geprüfte Fremdskripte

- Installer-Self-Update und Update-Monitor laden nur noch das neueste GitHub-Release (`/releases/latest`), nicht mehr den aktuellen `main`-Stand. Releases entstehen erst nach erfolgreicher CI auf genau diesem Commit. Der Versionskopf muss zum Release-Tag passen; ältere oder gleiche Versionen werden nie installiert (kein Downgrade). Bei Fehlern startet der vorhandene Installer unverändert weiter.
- Fremdskripte (Storage-Share-Helper, Community-App-Updater, CrowdSec) werden nicht mehr direkt per `bash -c "$(curl …)"` ausgeführt, sondern vollständig geladen, auf Inhalt und Bash-Syntax geprüft und erst dann gestartet. Vaultwarden-Backup-Tools kommen aus demselben festgepinnten Commit wie alle anderen Tools.
- Bugfix Pulse: Die Setup-Antwort wurde wegen doppelter stdin-Umleitung als Python-Code ausgeführt statt geprüft; automatische PVE-Registrierung in Pulse bekam dadurch kein Token. Antwort wird jetzt per Umgebungsvariable übergeben (gefunden durch ShellCheck).
- Aufräumen: veraltete Branding-Dateien V151/V153 und die doppelte `history.txt` entfernt; `HISTORY.md` ist die einzige Versionshistorie. Neuer Offline-Test für das Self-Update und zusätzlicher ShellCheck-Workflow. Pi-hole-Standardpasswort bleibt unverändert.

Bestehende Installationen bis V183 holen sich V184 noch einmal auf dem bisherigen Weg aus `main`; ab V184 gelten nur noch Releases. Ein lokal neuerer Installer (z. B. ein Test-Stand) wird nicht mehr überschrieben.

## V183 · IPv6-Erstinstallation und HAOS-Guest-Agent-Fix

- VM-IPv6 über einzelne geprüfte QEMU Guest Agent- und NetworkManager-Aufrufe statt eines Gast-Shellskripts. MAC/Profil eindeutig identifizieren, gespeicherte und aktive Adressen prüfen, bestehende SLAAC-Konfiguration erhalten, nur bei Bedarf reapply. Bei Timeout keine weiteren Schreibversuche in diesem Lauf; bei nicht unterstützten Gästen manuelle Warnung.
- Optionales Dual Stack direkt in der Installationskonfiguration: eigenes dauerhaftes ULA-Präfix /64 und Host-ID, Kollisionsprüfung mit geplanten Gast-IDs, Speichern nach Installationsbestätigung; neue unterstützte LXC werden im selben Installationslauf synchronisiert. HAOS erhält die ULA bereits im NetworkManager-Startprofil seiner individuellen Image-Kopie. Bestehende Opt-ins werden übernommen; Pause und rückfragefreier Optimalmodus bleiben erhalten. Offline-Tests für QGA-Aufrufe, Idempotenz, Timeout und HAOS-Startadresse.

Bei einer normalen Installation mit ausgewählten Gästen wird vor der Abschlussbestätigung optional nach IPv6 gefragt. Das eigene Router-ULA-Präfix und die freie Host-ID müssen ausdrücklich angegeben werden; eine IPv4-only-Installation bleibt möglich. Für den rückfragefreien Optimalmodus kann das IPv6-Opt-in zuvor im Wartungsmenü eingerichtet werden. Für andere Bridges, VLANs, Cluster oder VMs ohne passenden Agent/NetworkManager erfolgt keine automatische Konfiguration. Der Installer erzwingt keine öffentlichen IPv6-Adressen, Firewalländerungen oder neuen Router-DNS-Einträge.

Bereits korrekt konfigurierte VMs erhalten keine erneute Netzwerkänderung. Bei unterbrochenen QGA-Aufrufen kann eine gespeicherte, aber noch nicht aktive Adresse zurückbleiben; die nächste Synchronisierung prüft den tatsächlichen Ist-Stand. Kein automatischer VM-Neustart. Die Anwendung von Änderungen kann eine kurzzeitige Netzunterbrechung verursachen.

Falls die Konfiguration bewusst durch Umbenennen in `local-ipv6.json.paused` pausiert wurde, bleibt dies auch nach V183 erhalten. Erst nach Prüfung der aktuellen Version und des gespeicherten Präfixes kann sie wieder ausdrücklich aktiviert werden, indem die Datei zurückbenannt und `proxmox-managed-updates --ipv6-sync` ausgeführt wird. Anschließend lokale Erreichbarkeit und Persistenz prüfen.

## V182 · Lokales Dual Stack und sichere Docker-Wartung

- Opt-in Dual Stack mit frei wählbarem lokalem ULA-Präfix /64 und Bridge: Host und unterstützte systemd-LXC erhalten dauerhafte Adressen nach ID, VMs mit aktivem NetworkManager-Autoprofil über den QEMU Guest Agent. Vorschau, Bestätigung und Synchronisierung neuer laufender Gäste; keine Änderung von IPv4, Gateway, DNS, Firewall oder Portfreigaben. Nicht unterstützte Gäste bleiben manuell.
- Docker-Wartung wartet bis zu 180 Sekunden (10-Sekunden-Intervalle) auf Healthchecks. Bei Timeout bleiben Images und Build-Cache erhalten; unabhängige Journal-/APT-Wartung und TRIM laufen weiter, Warnung statt pauschalem Updatefehler. LVM-Aufrufe erben den Updater-Lock-FD nicht. Offline-Regressionstests ergänzt.

**Aktivierung:** Hauptmenü → Wartung & Einstellungen → IPv6. Alternativ als root (Beispielpräfix, unbedingt durch das eigene dauerhafte Router-ULA-Präfix ersetzen):

```bash
proxmox-managed-updates --ipv6-plan fd12:3456:789a::/64 vmbr0 100
proxmox-managed-updates --ipv6-apply fd12:3456:789a::/64 vmbr0 100
```

Der erste Aufruf zeigt den Plan ohne Netzwerkänderung. Der zweite speichert das Opt-in unter `/root/.config/proxmox-auto-updater/local-ipv6.json` und ergänzt die Adressen ohne Netzwerkneustart; eine NetworkManager-Reapply-Operation in VMs kann kurzzeitig die Verbindung beeinflussen. Die Gast-ID wird als Hex-Ziffernfolge im Adresssuffix übernommen (z. B. CT 103 → `::103`). Host-ID muss frei sein. Auf einen Einzelknoten und die gewählte ungetaggte Bridge/net0 beschränkt. Keine öffentlichen IPv6-Adressen oder DNS-Einstellungen werden erzwungen. Vorhandene statische LXC-IPv6-Konfigurationen werden nicht überschrieben; ausgeschaltete Gäste werden bei einem späteren Lauf berücksichtigt.

Host und systemd-LXC erhalten einen eigenen Boot-Dienst `proxmox-local-ipv6.service`. Bei VMs werden nur erreichbare Gast-Agenten mit NetworkManager und aktiver IPv6-Methode `auto` unterstützt; andere Systeme (einschließlich nicht erreichbarer HAOS-Gäste) müssen im Gast konfiguriert werden. QGA und DAD/Erreichbarkeit prüfen. Die automatisierte Synchronisierung läuft am Ende späterer Installationen und beim Auto-Updater, nachdem das Opt-in aktiviert wurde.

Für die reine DNS-Nutzung über IPv6 erst die Erreichbarkeit von einem LAN-Client testen, dann den lokalen DNSv6-Server im Router bekannt geben. Firewallregeln für IPv4 und IPv6 überprüfen. Das Tool konfiguriert weder Router noch Reverse Proxy. Ein anderes Präfix wird nicht automatisch migriert. Zum Aussetzen der Synchronisierung die Opt-in-Datei als root sichern und aus dem Konfigurationspfad entfernen; bereits eingerichtete Adressen bleiben bestehen und müssen bei Bedarf im Gast bzw. im Boot-Dienst gezielt entfernt werden.

## V181 · KitchenOwl Einkaufslisten

- KitchenOwl als optionale Docker-LXC-Anwendung mit mindestens 4 CPU-Kernen, ursprünglich 4 GB RAM (ab V199 2 GB) und 16 GB Root-Disk, persistentem SQLite-Volume, zufälligem JWT-Schlüssel, deaktivierter offener Registrierung, Logrotation und lokalem HTTPS. ID/IP frei wählbar, Kollisionsschutz ohne Löschen bestehender Gäste. Dashboard-Link, Auto-Updater und externe URL-Auswahl mit Präfix shop integriert. Erstkonto lokal anlegen, danach externe URL aktivieren.

## V180 · Automatische SSD-Speichereinheiten

- SSD-Gesamtkapazität, belegter, verfügbarer und reservierter Speicher werden unter 950 MB in MB und ab 950 MB in GB angezeigt; dezimale Einheiten und deutsche Zahlenformatierung. Prozentwerte bleiben unverändert.

## V179 · CPU/RAM-Icon und Update-Timer

- Redundanten CPU-Kartenkopf vollständig entfernt; CPU- und RAM-Symbole bleiben jeweils einmal mit sauberem Abstand sichtbar. Installer-Monitor prüft zu festen 5-Minuten-Zeitpunkten; bestehende Timer werden beim verwalteten Update migriert. Der reguläre Installationszeitpunkt bleibt unverändert.

## V178 · Speicherwartung und Auto-Release

- Tägliche konservative Speicherwartung für laufende CTs und unterstützte Linux-VMs, Docker-Image- und Build-Cache-Bereinigung, lokaler APT-Autoclean, Journal-Vacuum, TRIM, Speicherwarnungen und HAOS-Sonderbehandlung. Externe Caches bleiben erhalten. Docker-Logrotation wird zunächst geprüft und gemeldet. CPU-/RAM-Kachel ohne doppelte Überschrift und mit eigenen Symbolen; direkte Home-Assistant-JSON-Abfragen und stabile GitHub-Releases für verwaltete Updates.

## V177 · CPU/RAM und physische SSD

- CPU und RAM gleich groß nebeneinander mit separaten Balken; CPU-, Board- und SSD-Temperaturen kompakt darunter. Die bisherige RAM/SSD/Swap-Kachel zeigt die physische System-SSD mit Gesamtkapazität, belegten und direkt verfügbaren dezimalen MB, reserviertem Rest und separaten Root-/Thin-Pool-Balken. Automatische Erkennung für eindeutige Single-Disk-Root-LVM-Layouts, ohne doppelt gezählte Storage-Verzeichnisse oder NAS; bei fehlenden/mehrdeutigen Messwerten n/v. Thin-Pool-Belegung ist blockbasiert und gerundet, nicht NAND-Auslastung. Swap entfällt aus der Übersicht, Swap-Partition bleibt unverändert. Keine Änderung an Partitionen, Gästen, Branding oder Fail2Ban.

## V176 · Schutz und Speicher

- Schutz-Kachel ersetzt die bisherige Speicher-Kachel: Fail2Ban-Dienst, SSH- und Proxmox-Jail, aktive IP-Sperren, Fehlversuche seit Dienststart und konfigurierte Pushover-Aktion. Der vorhandene Ping-Dienst liefert alle 10 Sekunden nur aggregierte Schutzdaten; keine IP-Adressen, Tokens oder administrativen Aktionen. Fehlende oder veraltete Daten werden als n/v angezeigt. SSD-Temperatur in der CPU-Kachel neben CPU und Board; Speicher-Kachel RAM / SSD / Swap in dieser Reihenfolge, System-SSD mit Prozent, Balken und belegten dezimalen MB (nur Root-Dateisystem, nicht local-lvm). Bestehende Fail2Ban-, SSH-, Pushover- und Branding-Konfiguration unverändert. Zentrale Zeit: Nur die IANA-Zeitzone des Proxmox-Hosts ist maßgeblich (z. B. `timedatectl set-timezone Europe/Berlin`). UPPER liest sie über `/upper/timezone.json`, konvertiert Kuma-UTC-Zeitstempel einschließlich expliziter Offsets und Sommer-/Winterzeit, und verwendet für den Aktualisierungszeitpunkt den HTTP-Date-Header. Der Timer `proxmox-timezone-sync.timer` gleicht laufende verwaltete LXCs und die UPPER-Zeitzonendatei alle 15 Minuten ab, ohne Gastneustart; Host-NTP wird geprüft, nicht erzwungen. Neue unterstützte Anwendungsinstallationen übernehmen die Host-Zeitzone. Der normale Docker-Update-Lauf gleicht bei eindeutigem Compose-Projekt die Zeitzonenparameter von Kuma, Pi-hole, Paperless, Speedtest-Tracker und Mealie ab und startet bei tatsächlicher Konfigurationsabweichung nur den betreffenden Docker-Dienst neu (ohne Image-Pull in diesem Teilschritt). Mehrdeutige Layouts werden gemeldet statt überschrieben; Konfigurationssicherung und Rücksetzversuch bei Fehlern. Datenbank-UTC bleibt unverändert. Dashboard-Warn-/USV-Zeitdarstellung nutzt die Host-Zeitzone. Bestehende VMs, nicht unterstützte App-Zeitzonen, alte USV-Sonderkonfigurationen und gestoppte Gäste sind separat zu prüfen; der Wechsel von V175 auf V176 kann einen weiteren regulären Updater-Lauf benötigen.

## V175 · Fortschrittsbalken

- Fortschrittsbalken für CPU, RAM/Swap, Speicher, VM/LXC, Pi-hole, Netzwerk und USV; Leistungs-Mini-Verlauf aus tatsächlich beobachteten Messwerten. Dezimale Speichergrößen, deutsche Prozentwerte und Schutz vor alten Live-Renderern. Netzwerk-Maxima frei konfigurierbar (0 = Balken aus), Ping-Dienst bei Dashboard-Installation und verwalteten Updates. Bestehende Logos und Einstellungen bleiben erhalten.

## V174 · Monitoring und Schlummermodus

- Kompakte CPU-, Speicher-, VM/LXC- und Pi-hole-Kacheln, farbige Messwerte mit Goldorange und fließenden Übergängen, SVG-Symbole und Warnrahmen. Systemstatus, browserlokale Warnhistorie und System Alert (75 %), Schlummermodus 5/10/30/60 Minuten oder dauerhaft mit Countdown, blauem Endabschnitt und animierten Z. Netzwerk-Ping-Anzeige liest optional die Host-Messdatei; Host-Sampler separat aktivieren. Keine Änderungen an Logos oder DNS.

## V173 · Update-Verwaltung

- Modern Chime mit 100 % als neuer Standard; gespeicherte Einstellungen bleiben erhalten. Eigener Update-Reiter mit Versionsstatus, Zeitpunkt der Host-Prüfung, beobachteter lokaler Versionshistorie, Diagnose, GitHub-Verlauf und erneutem Statusabruf. Update-Badge am Menü, Ruhezeiten (optional), Export/Import der Browser-Ton- und Tab-Einstellungen, erneuter Abruf bei Wiederverbindung. Keine privilegierten Host-Aktionen aus dem Browser.

## V172 · Einstellungen und Benachrichtigungsklänge

- Einstellungen: gemeinsame viewport-begrenzte Dialoghöhe, feste Reiter, scrollbarer Inhalt und erreichbare Aktionsleiste; mobile Reiter horizontal scrollbar. Zehn lokal synthetisierte Benachrichtigungsklänge, 1-%-Lautstärkeschritte, einzeilige Prozentanzeige, keine überlappenden Testtöne, temporärer Teststatus. Update-Hinweis nur bei tatsächlich neuer Version; bestehende Klang-IDs und Einstellungen bleiben erhalten.

## V171 · Dashboard-Update-Klingelton

- Dashboard: Sanfter Update-Klingelton (2,5 Sekunden, standardmäßig 50 %, auch für bestehende Browser), einmal pro neuer verfügbarer Version. Klang, Lautstärke, Aktivierung und Testton in den Einstellungen. Browser-Audiofreigabe bei erster Interaktion. Update-Hinweise verwenden die numerisch neueste Version auf GitHub main statt einer Zwischenversion; direkte Aktualisierung durch den bestehenden Managed-Updater.

## V164 · Einmalige Migration bestehender Installationen

Diese Version benennt aktive Installer-Pfade, Hilfswerkzeuge und den Dashboard-Ordner um. **Bestehende Installationen nicht durch eine Neuinstallation ersetzen.** Der bisherige Auto-Updater kennt die neuen Dateinamen noch nicht. Einmalig auf dem Proxmox-Host als root ausführen:

```bash
REF=$(curl -fsSL https://api.github.com/repos/Technox90/homeatic/commits/main | python3 -c 'import json,sys;print(json.load(sys.stdin)["sha"])')
curl -fsSL "https://raw.githubusercontent.com/Technox90/homeatic/$REF/proxmox/tools/proxmox-migrate-layout" -o /root/proxmox-migrate-layout
python3 /root/proxmox-migrate-layout --ref "$REF"
# Erst nach erfolgreicher Vorprüfung:
python3 /root/proxmox-migrate-layout --ref "$REF" --apply
```

Die Vorprüfung verändert keine Installation. Die Migration übernimmt vorhandene Dateien und erzeugt eine root-geschützte Sicherung unter `/home/backups/proxmox-layout-*`. Bei Fehlern werden die Änderungen zurückgenommen. Bestehende Zertifikatsidentitäten und historische Sicherungen werden nicht umgeschrieben; eine neue CA wird nicht erzeugt. Zertifikate und CA-Vertrauenseinstellungen bleiben gültig. Ein bestehender Zertifikatsname bleibt bis zu einer bewusst geplanten Zertifikatsmigration bestehen. Alte Git-Commits bleiben unverändert. Anschließend funktionieren die neuen Auto-Updater-Pfade.

## Installation

Auf dem Proxmox-Host als `root`:

```bash
curl -fsSL https://link.2mycloud.de/proxmox -o /root/proxmox.sh && chmod +x /root/proxmox.sh && /root/proxmox.sh
```

Direkte RAW-Quelle:

```text
https://raw.githubusercontent.com/Technox90/homeatic/refs/heads/main/proxmox/proxmox.sh
```

Alternativ:

```bash
chmod +x proxmox.sh
./proxmox.sh
```

Seit V147 prüft der Installer beim Start automatisch GitHub `main`, validiert eine neue Version mit `bash -n`, sichert die lokale Datei und startet anschließend mit der aktualisierten Version neu.

## Hauptmenü

```text
O  Optimale Installation
1  Basis-Systeme
2  Apps & Dienste
3  Monitoring & Infrastruktur
4  Automation & Security
5  VMs / Betriebssysteme
6  Wartung & Einstellungen
7  Reset / Neuaufbau
I  Info / Diagnose
```

Nur Dashboard installieren/aktualisieren:

```text
1 → 2
```

Dashboard-Ansicht wechseln:

```text
1 → 3
```

## Dashboard

### Update-Modus V152

Der Installer prüft vor dem Update, ob der vollständige aktuelle Dashboard-Stand vorhanden ist. Ist er vollständig, läuft ein schnelles In-place-Update ohne Rücksetzen auf V139 und ohne erneutes Durchlaufen der historischen UI-Migrationen. Fehlen Pflichtmarker oder wurde Reset/Neuaufbau gewählt, wird einmalig der Kompatibilitäts-Bootstrap ausgeführt.


Installationspfad:

```text
/opt/dashboard/
```

### Eigene Logo-/Favicon-Dateien

Auf dem Proxmox-Host:

```text
/opt/dashboard/static/assets/logo.png
/opt/dashboard/static/assets/favicon.png
```

Repository-Platzhalter:

```text
dashboard/assets/logo.png
dashboard/assets/favicon.png
```

### Update-Regel

Ein normales Dashboard-Update:

- lädt **keine** Logo-/Favicon-Datei aus GitHub,
- überschreibt **keine** vorhandene Bilddatei,
- löscht **keine** vorhandene Bilddatei,
- setzt ein vorhandenes Custom-Favicon nicht zurück,
- übernimmt vorhandenen Dashboard-Namen und Branding-Einstellungen.

CSS/JavaScript des Brandings dürfen dagegen aktualisiert werden.

### Erst-/Neuinstallation

Nur bei Erstinstallation oder bewusstem Dashboard-Neuaufbau:

1. Zielordner wird angelegt.
2. Existiert `logo.png` nicht, wird der neutrale transparente Platzhalter geladen.
3. Existiert `favicon.png` nicht, wird der neutrale transparente Platzhalter geladen.
4. Bereits vorhandene Bilder bleiben unangetastet.

Standardwerte für eine generische Installation:

```text
Dashboard-Name: PVE Hardware Monitor
Fallback-Logo:  DASHBOARD
Fallback-Stil:  neon
```

Bei einer normalen interaktiven Erst-/Neuinstallation werden Dashboard-Name, Fallback-Logo-Text und Fallback-Design abgefragt.

Ist `logo.png` vollständig transparent oder nicht erreichbar, zeigt das Seitenmenü automatisch den Text-Fallback.

### Toolbar

Die obere Bedienleiste bleibt beim Scrollen sichtbar:

```text
Menü · LIVE · USV Online · Neustart · Herunterfahren
```

### Dashboard-Ansichten

- Boot Sequence
- Live Pulse
- Telemetry Flow
- Glass Motion
- Status Control

Werkzeug:

```text
/usr/local/sbin/proxmox-dashboard-views
```

## Enthaltene Dienste

Je nach Auswahl unterstützt der Installer unter anderem:

- Home Assistant OS
- Paperless-ngx
- PostgreSQL / Redis / Ollama für Paperless
- Pi-hole + Unbound
- Pi-hole Exporter
- NetAlertX
- Uptime Kuma
- Vaultwarden
- Caddy
- Stirling PDF
- ntfy
- Forgejo
- Syncthing
- Speedtest Tracker
- Scrutiny
- Mealie
- Proxmox Backup Server
- Pulse
- PVE-UPS
- Semaphore
- Pocket ID
- Prometheus
- Prometheus PVE Exporter
- Grafana
- CrowdSec
- Pangolin / Newt
- Gatus
- Homepage
- Nginx Proxy Manager
- EMQX

## Externe URLs

Unter **Wartung & Einstellungen → Externe URLs** können Webdienste über nginx und Let's Encrypt veröffentlicht werden.

Beispiel:

```text
dash.example.de
ha.example.de
paper.example.de
pdf.example.de
vault.example.de
up.example.de
```

Persistente Konfiguration:

```text
/home/Data/proxmox-installer/external-urls/config.json
/home/Data/proxmox-installer/external-urls/dns-records.txt
```

Logs / Backups:

```text
/home/diagnose/external-urls/
/home/backups/external-urls/
```

Proxmox VE selbst bleibt standardmäßig auf Port `8006`.

## Dateilayout

```text
/root/passwort/          aktive Passwörter, Tokens und Secrets
/home/passwort/          lokale Secret-Sicherung
/home/downloads/         Downloads und wiederverwendbare Artefakte
/home/backups/           Konfigurations-/Reparatur-Backups
/home/diagnose/          Diagnoseberichte und Logs
/home/img/               Images, Docker-/Template-/Ollama-Caches
/opt/dashboard/         installierter Dashboard-Code
```

## Dashboard-Modul

Die Dashboard-Installations- und Migrationslogik liegt in:

```text
proxmox/modules/dashboard.sh
```

Der Master-Installer lädt das Modul über einen unveränderlichen Git-Commit und prüft es mit `bash -n`.

Basisquellen:

```text
dashboard/collector.py
dashboard/app.py
dashboard/index.html
dashboard/branding-v154.css
dashboard/branding-v154.js
dashboard/assets/logo.png
dashboard/assets/favicon.png
```

## Pi-hole

Standard-Blocklisten:

- HaGeZi Pro
- HaGeZi TIF

Standard-Allowlisten:

- Homeatic-Allowlist aus diesem Repository
- HaGeZi Referral Native

Lokale DNS-/CNAME-Daten liegen im Repository unter `pihole/`.

## Secrets

Aktive Secrets:

```text
/root/passwort/
```

Lokale Sicherung:

```text
/home/passwort/
```

Keine Passwörter, Tokens oder privaten Schlüssel ins öffentliche Repository committen.

## Backups und Diagnose

```text
/home/backups/
/home/diagnose/
```

Vor produktiven Änderungen erzeugt der Installer an vielen Stellen zusätzliche komponentenspezifische Backups.

## Versionshistorie

Die ausführliche, chronologische Historie wird getrennt von dieser aktuellen Bedien-/Installationsdokumentation gepflegt:

➡️ **[HISTORY.md – vollständige nachvollziehbare Versionshistorie](HISTORY.md)**

Die belastbare GitHub-Historie reicht aktuell bis V113 zurück. Für frühere Versionsnummern existiert im heutigen Repository keine vollständige belastbare Dokumentation; fehlende Einträge werden deshalb nicht erfunden.

## Dokumentationsregel für zukünftige Releases

Bei jeder neuen Installer-Version müssen gemeinsam aktualisiert werden:

1. `README.md`, `proxmox/VERSION` und die Quellen unter `proxmox/src/` (danach `python3 proxmox/build.py`)
2. `proxmox/README.md`
3. `proxmox/HISTORY.md`
4. `proxmox/CHATGPT-HANDOFF.md`
5. passende GitHub-CI-Tests

In beiden README-Dateien steht der Versionsverlauf am Ende, mit den fünf neuesten Versionen (neueste zuerst). Die vollständige Historie bleibt in HISTORY.md erhalten.

> **Achtung:** Optimal-, Reset- und Neuaufbau-Funktionen können bestehende VMs/LXC oder Dashboard-Daten löschen. Vor destruktiven Aktionen Backups prüfen.

## Versionsverlauf – letzte 5 Versionen

### V199 · RAM-Standards und Installationsempfehlung

- Neue RAM-Standards: Home Assistant 8 GB (fest), Paperless/Ollama 16 GB, Pi-hole 1 GB, Uptime Kuma 2 GB, Stirling PDF 4 GB, Vaultwarden 1 GB, KitchenOwl 2 GB, PVE-UPS 512 MiB; Windows weiterhin 8 GB. Speedtest Tracker und Scrutiny bleiben optional verfügbar.
- 32 GB ohne Windows, 42 GB mit Windows. Bestehende Gäste und gespeicherte Profilwerte werden nicht automatisch verändert; keine Löschung und kein Neustart durch diese Versionsänderung. Die 512-MiB-Untergrenze gilt ausschließlich für PVE-UPS; andere Gäste behalten ihre bisherigen Mindestwerte, KitchenOwl nun mindestens 2 GB. Die Empfehlungen beruhen auf einer erfolgreichen RAM-Anpassung im laufenden Betrieb; Spitzenlast und frische Komplettinstallation sind nicht geprüft.

### V198 · Windows-IPv6 und Paperless-GPU-Zeitzonenabgleich

- Windows-VMs werden von der Linux-spezifischen IPv6-Synchronisierung ausgenommen. Paperless mit Ollama-GPU-Override wird bei korrekten Zeitzonen ohne unnötige Warnung geprüft; echte Konfigurationsfehler bleiben sichtbar.

### V197 · CPU-Last und I/O-Wartezeit

- CPU-Kachel und Browser-Tab zeigen CPU + I/O-Wartezeit bei gemeinsamem Messintervall, mit blau/violett geteiltem Balken. Aktive CPU und I/O bleiben getrennt messbar; CPU-Warnung basiert weiterhin auf aktiver CPU.

### V196 · Leistungskachel mit GPU-Modell

- Gemessene Leistung mit automatisch erkannten Grafikkartenmodellen. Dauerhafter Teilmessungshinweis entfällt; tatsächliche Summe bleibt unverändert.

### V195 · Uhrzeitkorrektur und Live-Messdaten

- Zukunftsdatierte Messwerte werden verlustfrei archiviert, Live-API und Zeitreihen filtern nach Serverzeit. CPU-Livewerte im 5-s-Takt, CPU-Verlauf und RAPL über monotone Messintervalle. Veraltete Werte werden eindeutig markiert; NVIDIA-DKMS-Header bei Standard-Kernel-Updates abgesichert.

**[Vollständige Versionshistorie](HISTORY.md)**
