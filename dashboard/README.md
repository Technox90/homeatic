# Proxmox Dashboard

Ausgelagerte Basisquellen des Proxmox-Dashboards.

## Aktueller Stand

**Dashboard-Stand: V169**

Dateien:

- `collector.py` – sammelt Host-/Hardware-/VM-/LXC-Metriken.
- `app.py` – Flask/Gunicorn API.
- `index.html` – Basis-Frontend.
- `branding-v154.css` – feste Toolbar und generisches Branding-Layout.
- `branding-v154.js` – generisches Branding, Titel, Logo-Fallback und Favicon.
- `assets/logo.png` – neutraler transparenter Logo-Platzhalter.
- `assets/favicon.png` – neutraler transparenter Favicon-Platzhalter.
- `views/` – auswählbare Dashboard-Darstellungen.

## V169

- Seitenmenü: Nur die Diensteliste mit Kategorien scrollt. Einstellungen und GitHub bleiben mit einer durchgehenden Trennlinie am unteren Rand sichtbar, auf Desktop und Mobilgeräten. Bestehende Links und Kategorien bleiben unverändert.

## V168

- Browser-Tab: Leistungsanzeige einheitlich als `Leistung 19,60 W` statt `Teil 19,60 W`; Messwertberechnung und Kennzeichnung der Teilleistung im Dashboard bleiben unverändert.

## V167

- Netzwerk- und Datenträger-Übertragungsraten in dezimalen B/s, kB/s, MB/s, GB/s bzw. TB/s (Faktor 1000), einschließlich Diagrammachsen. Automatische Skalierung; Rohdaten, Speichergrößen und RAM-Einheiten unverändert.

## V166

- Ausschließlich lokale Host-Leistungsdaten: IPMI/DCMI hat Vorrang; andernfalls CPU-Package (oder vorhandener CPU-Teilbereich) plus separater Intel-RAPL-DRAM-Wert. Cores/Uncore nicht doppelt zählen. GPU separat ausweisen, wenn ihre Unabhängigkeit vom CPU-Messbereich nicht nachgewiesen ist; ohne CPU/DRAM kann GPU als Teilleistung angezeigt werden.
- Teilleistung wird in Kachel und Browser-Tab ausdrücklich gekennzeichnet. Fehlende Werte werden nicht geschätzt. Keine Smart-Home-, MQTT- oder externen Strommesser; USV/Pi-hole bleiben getrennt.

## V165

- Ladeanimation: führendes Wort „Dashboard“ wird ausschließlich im Ladebildschirm entfernt (z. B. `Dashboard EXAMPLE` → `EXAMPLE`). Gespeicherter Name, Seitentitel, Tab-Titel und Branding bleiben unverändert.

## V164

- Boot-Animation: exakt der in den Einstellungen hinterlegte Name, kein zusätzliches Präfix.
- Aktiver Pfad: `/opt/dashboard/`.

## V163

- Neustart und Herunterfahren nutzen skalierbare SVG-Icons statt Schriftzeichen.

## Freigabestand V162

- Freigabestand mit allen V161-Funktionen: individuell konfigurierbare aktive/inaktive Browser-Tab-Titel und priorisierte Update-Hinweise.
- Logo wird bei unveränderten Einstellungen während der laufenden USV-Statusabfragen nicht erneut geladen; bewusste Branding-Aktualisierung bleibt möglich.
- V162 enthält die bisherigen Änderungen kumulativ; der bestehende automatische Update-Zeitplan und die Opt-in-Einstellungen bleiben unverändert.

## Browser-Tab-Anzeige V161

- Browser-Tab-Anzeige in den Dashboard-Einstellungen getrennt für aktive und inaktive Tabs konfigurierbar.
- Standard: aktiv nur Name; inaktiv Name → CPU/RAM → Leistungsaufnahme. Wechsel alle 5 Sekunden, Update-Hinweise alle 3 Sekunden.
- Update-Hinweise haben optional Vorrang; Messwerte und Versionsstatus werden aus bestehenden Abfragen übernommen. Speicherung lokal pro Browser, ohne Änderungen an Logos oder Favicons.

## Branding V160

- Zusammenführung der parallelen V159-Änderungen: `randMenuLogo`, mittiger Titel, Logo bis 350 × 60 px sowie zugängliche mobile Power-Icons.
- Branding-Script erhält eine stabile ID; alte Update-Marker bleiben kompatibel.
- Beide verpflichtenden CI-Prüfungen laufen bei jedem Pull Request auf main, auch bei reinen Dokumentationsänderungen.
- Lokale Logo- und Favicon-Dateien bleiben unverändert.

## Branding V159

- Aktive Branding-IDs und CSS-Klassen ohne Versionssuffix; das Logo verwendet `randMenuLogo`.
- Konfigurierter Dashboard-Titel wird auf Desktop und Mobilgeräten mittig angezeigt.
- Manueller und automatischer Updatepfad verwenden dieselben Branding-Quellen; lokale Logos/Favicons bleiben unverändert.

Die bestehenden Dateinamen und internen Update-Marker bleiben aus Kompatibilitätsgründen erhalten.

## Feinschliff V154

Der kombinierte Hamburger-/Logo-Toggle bleibt links angeordnet, wird aber optisch freier dargestellt: größeres Logo, kein sichtbarer Rahmen und transparenter Grundzustand. Die komplette Klickfläche bleibt erhalten.

## Toolbar V153

Die feste obere Leiste ist in drei Bereiche geteilt:

```text
links:  ☰ + Logo
mitte:  LIVE + USV Online
rechts: Neustart + Herunterfahren
```

Der kombinierte Hamburger-/Logo-Button ersetzt den früheren separaten Menübutton und öffnet bzw. schließt das Seitenmenü. Das Seitenmenü selbst besitzt keinen zusätzlichen sichtbaren Kopf oder X-Button mehr.

## Update-Modus V152

Ein bereits aktuelles Dashboard wird bei einem normalen Update in-place aktualisiert. Die vorhandenen `app.py`, `index.html` und `collector.py` werden nicht mehr durch die alte V139-Basis ersetzt. Historische UI-Migrationen werden nur noch als Kompatibilitäts-Bootstrap für alte/unvollständige Installationen oder Neuaufbauten ausgeführt.

## Branding-Regel V151

Die Repository-Bilder sind absichtlich **leer/transparent** und enthalten kein persönliches Branding.

Auf einer installierten Maschine liegen eigene Bilder unter:

```text
/opt/dashboard/static/assets/logo.png
/opt/dashboard/static/assets/favicon.png
```

Ein normales Dashboard-Update überschreibt diese beiden Dateien **niemals**.

Nur bei einer Erst-/Neuinstallation werden die neutralen Repository-Platzhalter geladen – und auch dann nur, wenn die jeweilige Zieldatei noch nicht vorhanden ist.

Ist `logo.png` leer/transparent oder fehlt, verwendet das Menü automatisch den konfigurierten Text-Fallback.

## Installation

Seit V139 werden die Dashboard-Basisquellen nicht mehr als große Heredocs im Master-Installer gepflegt. Der Installer lädt die Quellen versionsgebunden in den persistenten Downloadbereich und installiert sie nach:

```text
/opt/dashboard/
```

Die vollständige Installations-, Update- und Migrationslogik liegt in:

```text
proxmox/modules/dashboard.sh
```

Dokumentation:

- [Proxmox Installer README](../proxmox/README.md)
- [Versionshistorie](../proxmox/HISTORY.md)

## V194 · GPU- und SSD-Hardwaretelemetrie

- Bei erkannter Grafikhardware zeigt die CPU/RAM-Karte die GPU-Temperatur direkt unter der CPU-Temperatur; rechts daneben steht die GPU-Auslastung groß mit eigenem Balken über die beiden Spalten Board und SSD. Ohne GPU bleibt das Layout unverändert. Unbekannte Werte werden als n/v dargestellt, gemessene 0 % bleiben gültig.
- Nouveau-Temperatur wird im bestehenden Verlaufsdiagramm erfasst; NVIDIA-SMI und AMD bleiben unterstützt. Modell, Treiber und vorhandene Lüfter-, VRAM- und Leistungswerte stehen im Tooltip der GPU-Zeilen. PCI-Passthrough-Geräte können erkannt werden, ihre Gast-Telemetrie wird nicht erfunden.
- SSD-Speicherbelegung und SMART-Gesundheit sind getrennt. NVMe-Lebensdauer bzw. validierte Crucial/Micron-ATA-202-Werte werden angezeigt, unbekannte Herstellercodierungen bleiben n/v. Kapazitäts-, SMART- und Temperaturwarnungen bleiben aktiv. Die LVM-Berechnung bleibt unverändert.
- Fail2Ban-Rahmen werden ausschließlich anhand der Schutzdaten bewertet: Grün bei vollständigem Schutz ohne aktive Sperre, Gelb bei aktiven Sperren, Rot bei bestätigtem Ausfall oder unvollständigem Schutz und neutral bei unbekanntem Status. Historische Fehlversuche oder die Root-Belegung lösen keinen roten Schutzrahmen aus. Der SMART-Abruf enthält die Geräteidentifikation zur sicheren Herstellerzuordnung.
- Leistungskachel und Browser-Tab addieren die frische, separat erfasste NVIDIA-GPU-Leistung zum CPU-Package und DRAM (Teilmessung). CPU-Kerne/Uncore werden nicht zusätzlich zum Package gezählt. Liegt eine IPMI/DCMI-Gesamtmessung vor, bleibt sie unverändert. GPU-Watt werden separat angezeigt; unklare oder alte GPU-Messwerte werden nicht addiert. Der 15-Minuten-Verlauf trennt Messungen unterschiedlicher Sensor-Kombinationen.
- Der verwaltete Dashboard-Updater ändert den installierten Collector nur an eindeutig bekannten Stellen (Syntaxprüfung, Backup, idempotent). Datenbank, Logo, Favicon und Einstellungen werden nicht ersetzt.
- Tests: `python3 proxmox/tests/test-hardware-telemetry.py`, `node dashboard/tests/hardware-telemetry.test.js`.

## V195 · Uhrzeitkorrektur und Live-Messdaten

- Bei Uhrzeitsprüngen werden zukünftige SQLite-Messwerte transaktional aus der aktiven Historie in `metrics_clock_quarantine` archiviert, inklusive ursprünglicher vollständiger JSON-Zeile. API filtert nach Serverzeit; gültige Daten und Einstellungen bleiben erhalten.
- Die CPU-Kachel misst über /proc/stat-Differenzen im 5-s-Abfrageintervall, der Verlauf aggregiert das vollständige Collector-Intervall. CPU-Sample und RAPL werden pro Boot monoton abgegrenzt; kurzfristige Lastspitzen können zwischen den Messungen weiterhin geglättet sein.
- Die LIVE-Anzeige verwendet das tatsächliche Datenalter. Nach 45 s sichtbar als VERALTET; Hintergrund-Warnungen berücksichtigen weiterhin die Browser-Drosselung.
- Managed Update aktualisiert nur bekannte Bereiche von app.py/collector.py, startet die beiden Messdienste neu und prüft die lokale API. Konfiguration, Logo, Favicon und gültige Historie bleiben erhalten.
- Regression: `python3 proxmox/tests/test-clock-recovery.py`, Browser- und Ping-Tests.

## V196 · Darstellung der Leistungskachel

- Die Kachel benennt automatisch das Modell einer separat per NVIDIA-Treiber gemessenen Grafikkarte. Die Intel-CPU-Grafik wird nur bei erkannter integrierter PCI-Funktion im CPU-Package-Label erwähnt; eine diskrete Intel-Grafikkarte wird nicht als CPU-Grafik interpretiert.
- Der Titel „Gemessene Leistung“ kennzeichnet die Summe verfügbarer Komponenten; „Gesamtleistung“ bleibt der IPMI/DCMI-Gesamtmessung vorbehalten. Der bisherige lange Teilmessungshinweis ist nur noch als Tooltip erreichbar. Die Anzahl erkannter GPUs wird nicht als Leistungszeile angezeigt.
- Unbekannte Modelle fallen auf generische Namen zurück. CPU-Package, DRAM und separat gemessene NVIDIA-Leistung werden wie bisher ohne Doppelzählung kombiniert. Ältere oder fehlende GPU-Daten werden nicht addiert. Die Historie trennt unterschiedliche Messgrundlagen.
- Browser- und Hardware-Telemetrietests prüfen Modellnamen, gemischte Intel/NVIDIA-Konfiguration, fehlende Sensoren und IPMI-Gesamtleistung.

## V197 · CPU-Last und I/O-Wartezeit

- CPU-Kachel und Browser-Tab zeigen CPU + I/O-Wartezeit bei gemeinsamem Messintervall, mit blau/violett geteiltem Balken. Aktive CPU und I/O bleiben getrennt messbar; CPU-Warnung basiert weiterhin auf aktiver CPU.
- Live-Paar aus denselben /proc/stat-Differenzen, Rückfall auf das zusammengehörige Collector-Paar bei fehlendem Live-Paar. Keine Kombination unterschiedlich alter Werte.
- I/O-Warnung getrennt bei 80 % über 120 s. CPU-Warnung wie bisher.
- Die erste Aktualisierung vom alten Updater installiert die neue Oberfläche und die neuen Tools; der zweite Lauf installiert den API-Block.
- Tests: Browser-Tab, Hardware-Telemetrie, Zeitkorrektur und idempotente V196→V197-Migration.
