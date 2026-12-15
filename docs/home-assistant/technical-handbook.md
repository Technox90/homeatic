# Home Assistant – Technisches Handbuch

**Stand:** 15.12.2026; letzter bestätigter Live-Stand: 13.12.2026, V2, 41 YAML-Automationen. Betreiber: Technox90. Keine privaten Entitätskennungen, Gesundheitsdaten, Adressen, Zugangsdaten oder Betriebsprotokolle veröffentlichen.

Dieses Handbuch beschreibt den rekonstruierten Soll- und Installationsstand, nicht eine vollständig exportierte aktuelle Instanz. Historische und abgelöste Lösungen stehen in [Reparaturhistorie](light-automation-repair.md). Die [Inventur und Wiederherstellung](inventory-and-recovery.md) erklärt, wie der noch fehlende vollständige private Ist-Stand erfasst wird. **Eine erfolgreiche Syntaxprüfung oder Installation ist keine physische Abnahme.**

## 1. Systemgrenzen, Quellen und Status

- Home Assistant OS als QEMU-VM auf Proxmox, Core in Container homeassistant; zuletzt gemeldete Version 2026.12.2.
- Konfigurationswurzel /config; Automationsdefinitionen in automations.yaml; verwaltetes Package repairkit_control_v1.yaml. Recorder SQLite; Entitätsregistrierung und UI-Dashboards in .storage.
- Quellen: ursprünglicher Auszug von zwölf Lichtautomationen (11.12.), lokale Installations-/Korrekturskripte, lesender Audit der 40 Automationen (13.12.), V2-Installationsausgabe, WLED-GET-Abfrage, nachfolgendes Live-Template, Recorder-/Diagnoseausgabe und sechs bestätigte Flurtests. Kein vollständiger Post-V2-Export aller 41 Definitionen vorhanden.
- Versionsfolge: 36 → 37 → 40 → 41 YAML-Automationen. Registry kann zusätzlich nicht verfügbare Alt-Einträge anzeigen. Nicht mit geladenen oder aktiven Automationen gleichsetzen.
- V2 ändert sieben vorhandene Definitionen: Sicherheitsabschaltung, Flur, PC-Orientierung, vier Heizungsregeln. Eine Diagnoseautomation hinzugefügt. Alle übrigen Definitionen beim Patch auf Gleichheit geprüft.
- Keine Freigabe zur Veröffentlichung eines Releases oder zum Merge in den Hauptbranch.

## 2. Betriebsregeln und Prioritäten

1. Alarmabläufe haben Vorrang. Normale Lichtregeln und Zeitlimit prüfen den bestehenden Alarmwächter; dessen tatsächliche Rückmeldungen separat abnehmen.
2. Fensterschutz darf manuelle Heizungs-/Lüftereinstellungen vorübergehend überschreiben, um bei offenem Fenster abzuschalten.
3. Expliziter manueller Heiz-/Lüftermodus bleibt aktiv, bis der Nutzer die Automatik freigibt. Nicht durch eine Zeitgrenze oder Neustart zurücksetzen.
4. Normale Lichtsteuerung respektiert manuelles EIN, Dimmen/Farbe sowie definierte Schutzhelfer. Nach manuellem AUS ist eine neue gültige automatische Einschaltanforderung erlaubt; kein periodisches Zwangseinschalten allein aufgrund bestehender Belegung.
5. Die unabhängige 60/65/70-Minuten-Sicherheitsabschaltung ist die vereinbarte Ausnahme vom manuellen Lichtvorrang, **jedoch nur bei erfüllten Raum-, PC-, Tür-, Geräte- und Alarmschutzbedingungen**.
6. Bei unbekannter Präsenz/Leistung/Fensterstellung konservativ handeln. Keine fehlenden Messwerte als sicher frei oder als 0 W behandeln. Nicht alle älteren, unveränderten Automationen sind diesbezüglich verifiziert.

## 3. Lichtsteuerung – Räume und Ablauf

| Bereich | Eingänge / Auslöser | Aktionen / Bedingungen | Abnahme |
|---|---|---|---|
| Flur | Bewegung, Wohnungstür, weitere Wiederanlauf-/Kontrollereignisse der bestehenden Regel | Automatisch EIN nur bei gültiger Anforderung und ausgeschaltetem Ziel; nachts 2 % RGB 255/255/255; AUS nach 90 s zusammenhängender Abwesenheit und automatischer Zuständigkeit | 6/6 real bestanden nach V2 |
| Flur-Nachtfilter | Schlafzimmertür und Bewegung im Schlafzimmer | Historisch vorgesehene Korrelation: 2 s Prüfverzögerung, 7 s Zeitfenster; genaue aktuell installierte Bedingung im vollständigen Export abgleichen | Offen |
| Küche | Küchenbewegung, Erreichbarkeit Hauptlicht | Decke bevorzugen; Unterbau ausschließlich bei nicht verfügbarem Hauptlicht; 90 s Abwesenheit, erneute Bewegung unterbricht; keine direkte Ansteuerung der getrennten Schrankrelais aus Bewegungsregel | 8/8 früher bestanden; reguläre 90 s im Audit bestätigt; echter Ausfall des Hauptlichts offen |
| Bad | Bewegung, Tür, Bademodus, Lichtzustand | 300 s Abwesenheit; geschlossene Tür/Bademodus schützen; normale Regel darf manuelles EIN nicht überschreiben | Wiedereinschalten und externe Rückmeldungen offen |
| Bad-Taster | Lokaler Lichttaster | Eigenständige Regel für Badlicht und Spiegel; Modus beachten | Vollständige aktuelle Trigger/Verzweigungen fehlen |
| Bad-Modus | Bademodus und dessen Änderungen | Lichtbestätigung per Szene, Sprachansage, automatische Beendigung; Wiederherstellung der Szene | Vollständige aktuelle Zeiten/Trigger fehlen |
| WC | Tür offen/zu, Bewegung innen/außen, Neustart und Kontrolle | Belegungsautomat; AUS nach 90 s entsprechend Belegungszustand, historisch 30 s unklarer Ausgang und 3 min offene Tür; explizite Sperre schützen | V2-Gesamttest offen; exakte aktuelle Zustandsübergänge exportieren |
| Arbeitszimmer | PC-Leistung, Präsenzsensor, Alarm | Historisch PC EIN >120 W, AUS <60 W für 30 s; 300 s Raum frei; Kontrolle alle 15 s; nur eigene automatische Beleuchtung regulär abschalten | Frühere Recorder-Abschaltung bestätigt; V2 offen |
| Esszimmer | Präsenz, Regal- und Schranklicht | Zwei getrennte Wächter; keine gegenseitige Besitzüberschreibung; 60 min Zeitlimit plus 90 s frei | Ungewollte synchrone Schaltungen offen |
| PC-nahe Dekoleuchten | PC-Leistung, separate Taster-/PC-Regeln | Zwei unabhängige Zeitlimits, nur bei PC <60 W abschalten | Langzeittest offen |
| Kaffeemaschinen-Deko | Küchenbewegung, Geräteschalter und Betriebszustand | Zeitlimit bei 90 s frei, Schalter 330 s aus, Zustand in zulässiger Leerlaufliste; keine Zwangseinschaltung durch Zeitlimit | Langzeittest offen |
| Bett | PC-Zustände, Orientierungslicht, separate Bettregel | Eigenständige Bestandslogik; Ursachenprotokoll erfasst Licht; **kein eigenes V2-Zeitlimit** | Offen |

### Flurprofil V2 – exakte Verzweigung

Nachtbedingung: lokale Stunde >=22 oder <6 oder Sonne unter Horizont. Beide Einschaltpfade (Bewegung und PC-Orientierung) verwenden dieselbe Profilfunktion. RGB/RGBW/RGBWW/HS/XY-fähige Leuchte erhält brightness_pct 2 und rgb_color [255,255,255]. Reines CCT-Gerät erhält 2 % und max_color_temp_kelvin (kältestes unterstütztes Weiß). Bei unbekannten Fähigkeiten Abbruch ohne hellen Fallback. Am Tag ursprüngliche Daten beibehalten, Bewegungsprofil ohne Dimmwert ergänzt um 25 %. Das Tagesprofil der PC-Orientierung wird nicht pauschal geändert. Keine nachträgliche erzwungene Dimmung einer manuell eingeschalteten Lampe. PC-Orientierung historisch beide PCs <60 W für 30 s, nach Sonnenuntergang/vor Sonnenaufgang; deren separate Abnahme fehlt.

Illustratives, anonymisiertes YAML (kein direkt installierbarer Ersatz):
```yaml
action: light.turn_on
target:
  entity_id: light.example_hall
data:
  brightness_pct: 2
  rgb_color: [255, 255, 255]
```

### Normaler Lichtbesitz und Freigabe

Raumbezogene Texthelfer dokumentieren idle, auto:<Ziel>:<Kontext>, attempted:<Ziel>:<Kontext>, manual:on, manual:off und manual:hold. Besitz vor eigenem Einschalten markieren; bei eindeutig fremder Änderung normalen automatischen Besitz entziehen. Manuelles AUS blockiert keine neue gültige Einschaltflanke. Rückmeldung eines eigenen AUS darf nicht als manuelles AUS erhalten bleiben. Zwei Küchenleuchten dürfen nicht gegenseitig die Besitzinformation überschreiben; Korrektur vom 11.12. installiert. Kontextlose externe Änderungen sind nicht sicher als manuell identifizierbar. Sicherheitszeitlimit deshalb separat.

```mermaid
flowchart TD
 A[Neue Einschaltanforderung] --> B{Alarm oder Schutz aktiv?}
 B -->|Ja| C[Keine normale Aktion]
 B -->|Nein| D{Ziel aus und verfügbar?}
 D -->|Nein| C
 D -->|Ja| E[Besitz speichern und Profil einschalten]
 E --> F{Abwesenheit durchgehend und eigener Besitz?}
 F -->|Nein| G[Warten oder manuell schützen]
 F -->|Ja| H[Automatisch ausschalten]
 G --> F
```

## 4. Unabhängige Sicherheitsabschaltung V2

Implementierung: eine Automation, mode queued, max 50, tick alle 30 s und Lichtzustandsauslöser. Elf unabhängige Zweige, keine Einschaltaktion. Persistenter Texthelfer je Ziel: idle oder start_epoch|phase|last_attempt_epoch. Phase 0 = vor Versuch; 1 = erster Versuch; 2 = zweiter Versuch; 3 = Meldung abgesetzt. Bestätigtes AUS setzt idle; unbekannt/nicht verfügbar löscht den Zeitstempel nicht. Bestätigter neuer AUS→EIN-Zyklus startet neu. Initialisierung bei beobachtetem EIN ohne gültigen Speicher über last_changed. Zeit bei Ausfall nicht sicher rekonstruierbar.

| Ziel | Zusätzlicher Schutz, der vor Abschaltung erfüllt sein muss |
|---|---|
| Flur | Bewegungsmelder 90 s frei |
| Küche Decke | Küchenbewegung 90 s frei |
| Küche Unterbau | Küchenbewegung 90 s frei |
| Bad | Bewegung 300 s frei, Tür offen laut Sensor, Bademodus aus |
| WC | Innen- und Außenbewegung je 90 s frei, Sperre aus, Belegung Leer/Verlassen oder Tür offen |
| Arbeitszimmer | Präsenz 300 s frei und PC-Leistung gültig <60 W |
| Esszimmer Regal | Bewegung 90 s frei |
| Esszimmer Schrank | Bewegung 90 s frei |
| PC-Regal | PC-Leistung gültig <60 W |
| PC-Tisch | PC-Leistung gültig <60 W |
| Kaffee-Deko | Küchenbewegung 90 s frei, Geräteschalter 330 s aus, Zustand ready/inactive/standby/finished/off |

Globaler Alarmwächter bleibt erhalten. Bei Phase 0 und Alter >=3600 s: Phase/Versuchszeit speichern, Schutz und Lichtzustand erneut prüfen, ersten AUS-Befehl senden. Phase 1: Alter >=3900 s UND >=300 s seit erstem Versuch; zweiter Versuch mit erneuter Schutzprüfung. Phase 2: Alter >=4200 s UND >=300 s seit zweitem Versuch; Pushover priority 1, wenn weiterhin EIN und Schutz frei. Schutzbedingungen können alle Schritte verschieben. Nicht als garantiertes absolutes 60-Minuten-Limit bezeichnen. Nach einer Benachrichtigung kein weiterer Versuch im gleichen Zyklus definiert. Bei einem Schutzwechsel zwischen Phasenspeicherung und erneutem Guard kann eine Phase ohne tatsächlichen Befehl fortschreiten; separater Randfalltest bzw. Korrektur nötig. Auch Benachrichtigungsfehler separat testen. Initialisierung und Tick live bestätigt, tatsächliche Abschalt-/Benachrichtigungskette noch nicht abgenommen.

```mermaid
flowchart TD
 A[Aus nach Ein oder Tick] --> B{Lichtzustand}
 B -->|Aus| C[Speicher idle]
 B -->|Unbekannt| D[Speicher erhalten]
 B -->|Ein| E[Zeitstempel validieren]
 E --> F{Alarm und Raum frei?}
 F -->|Nein| D
 F -->|Ja| G{Phase und Zeit erreicht?}
 G -->|0 ab 60 min| H[Versuch 1]
 G -->|1 ab 65 min und 5 min Abstand| I[Versuch 2]
 G -->|2 ab 70 min und 5 min Abstand| J[Pushover]
 G -->|Sonst| D
```

## 5. Nachtabschaltung und PC-Abhängigkeiten

Historische Nachtdefinition: HA-Start, 05:00 Uhr Morgenreset, Startbereitschaft, Modus Automatik/Badezimmer schützen, PC-Scharfschaltung bei einem PC >120 W für 10 s, Abschaltanforderung beide PCs <60 W für 30 s, mehrstufige Phasen und Abbruch bei geänderten Schutzbedingungen. Historisches Nachtfenster enthält 21 Uhr; aktuelle vollständige Zeit-/Phasenliste nicht vorliegend. Sonnenuntergang wird separat gespeichert. Reaktiviert mit Besitz- und Anwesenheitsprüfungen, nicht alle historischen Dekoziele sind zugeordnet. PC-Orientierung ist separate Einschaltquelle (Flur, Schrank, Bett). Arbeitsplatz-PC, Bettlicht und weitere PC-Schaltregeln nicht mit Nachtabschaltung verwechseln. Alarm-Szenen dürfen vorherige Zustände wiederherstellen. Keine verifizierte vollständige End-to-End-Abnahme der Phasen.

## 6. Heizung – vier Räume und einzelner Lüfter

Vier unabhängige Raumregeln (Schlafzimmer, Küche, Bad, weiterer Raum), Tado-Rückmeldung V2 in allen vier installiert. Pro Raum manuelle Sperre, persistenter Fensterspeicher und erwarteter Kontext/Sollwert. Öffnung nach 5 s stabil: vorherigen HVAC-Modus und Sollwert speichern, OFF. Schließen nach 30 s stabil: gespeicherten Zustand wiederherstellen, erst bei passender Bestätigung Speicher leeren. Bei unbekanntem Zustand keine automatische Wiederaufnahme. Bei gespeichertem AUTO: wenn bereits auto mit passender Temperatur (Toleranz <0,11 °C) gemeldet wird, beibehalten; sonst bei unterstütztem heat festen Sollwert im Modus heat restaurieren. Das ist keine Garantie für die Wiederaufnahme des nativen Zeitplans. Manuelle Sperre bleibt erhalten.

Schlafzimmer-Winterbetrieb: Sonne unter Horizont ODER vor 08:00, Monate Oktober–April. Unter 19 °C Ziel 21 °C; ab 21 °C Zwischenziel 19 °C; automatischer Maximalwert 22 °C. Historische Sommergrenze Mai–September 18 °C nur automatisch; aktuelle Implementierung per Export abgleichen. V2 fügt vor alter OFF-Sperre gezielten Wiederanlauf ein: Fenster mindestens 30 s geschlossen, Speicher idle, Sperre aus, Gerät off, Nacht/Winter, gültige Temperatur <19 °C, heat unterstützt, Ziel innerhalb min/max_temp, keine gleichartige ausstehende Anforderung innerhalb 30 s. Erwarteten Kontext setzen, Schutz erneut prüfen, climate.set_temperature mit hvac_mode heat, 21 °C. Andere Raumregeln erhalten reguläre Zeitpläne; kein zusätzlicher Nacht-Wiederanlauf aus OFF für alle Räume behauptet.

Temperaturquelle: gültigen kombinierten Sensor bevorzugen; ansonsten arithmetisches Mittel der gültigen Einzelwerte, bei nur einem gültigen Wert diesen nutzen; bei keinem gültigen Wert keine temperaturabhängige Aktion. Kombinierter Sensor im letzten Live-Check unknown; noch nicht repariert. Ein realer Heizungswiederanlauf nach V2 ist noch offen.

Tado-Erwartungsprüfung für passende verzögerte Rückmeldungen von 12 auf 60 s erweitert. Kontextlose AUTO-Übergänge werden nicht automatisch als manuelle Sperre interpretiert; ausdrückliche HA-Benutzerbefehle und bestehende manuelle Sperren bleiben wirksam. Externe manuelle Bedienung ohne Kontext kann trotzdem ununterscheidbar sein. Fix beseitigt die zuvor beobachtete AUTO/HEAT-Blockade, nicht alle denkbaren Konflikte mit Zeitplänen.

Lüfter: einziger gekoppelter Schlafzimmerlüfter; tatsächliche HVAC-Heizaktion bzw. Ventilwert als Ersatz. Heizen → EIN; Heizpause → AUS; Fenster offen → AUS, vorherigen Modus/Prozentwert speichern und nach Schließen entsprechend manueller Freigabe/Heizbedarf wiederherstellen. Historie bestätigt Heiz-/Pause-Kopplung; Wiederherstellung aus laufendem manuellem Betrieb und Neustart separat testen.

```mermaid
flowchart TD
 A[Sensor oder Kontrollereignis] --> B{Fenster offen stabil?}
 B -->|Ja| C[Speichern, Heizung und Lüfter aus]
 B -->|Nein| D{Fenster sicher geschlossen?}
 D -->|Nein| E[Keine automatische Heizfreigabe]
 D -->|Ja| F{Gespeicherter Fensterzyklus?}
 F -->|Ja| G[Wiederherstellen und bestätigen]
 F -->|Nein| H{Automatik freigegeben?}
 H -->|Nein| I[Manuellen Zustand erhalten]
 H -->|Ja| J{Winter-Nacht und unter 19 Grad?}
 J -->|Ja| K[Heizen mit Ziel 21 Grad]
 J -->|Nein| L[Bestehende Regelung]
 K --> M[Lüfter folgt tatsächlicher Heizaktion]
```

## 7. Helfer und Datenmodell

| Helfergruppe | Typ | Bedeutung |
|---|---|---|
| Lichtbesitz Flur/Küche/Bad/WC/Arbeitszimmer/Regal/Schrank | input_text | idle, auto, attempted, manual:on/off/hold |
| Lichtlimit je elf Zielen | input_text max 100 | idle oder Startzeit/Phase/Versuchszeit |
| Heizmodus je vier Räumen | input_boolean | on manuell, off Automatik |
| Heiz-Fensterspeicher je vier Räumen | input_text | idle oder w&#124;HVAC-Modus&#124;Sollwert |
| Heiz-Erwartung je vier Räumen | input_text | Kontext&#124;Epoch&#124;Aktion&#124;Modus&#124;Sollwert |
| Lüftermodus | input_boolean | manuell/automatisch |
| Lüfter-Fensterspeicher | input_text | idle oder w&#124;Zustand&#124;Prozent&#124;Preset |
| Lüfter-Erwartung | input_text | Kontext/Zeit/erwarteter Zustand; genaue aktuelle Varianten exportieren |
| WC | input_select und input_boolean | Belegung und ausdrückliche Automatik-Sperre |
| Bademodus | input_boolean | Bad-Schutz |
| Alarmstatus | input_boolean, externe Binärsensoren, laufende Alarmregel | Globaler Schutz |
| Nachtabschaltung | input_boolean und input_select, Zeithelfer | Startbereitschaft, PC-Scharfschaltung, Betriebsmodus, Phasen, Sonnenuntergang |
| Kombinierte Temperatur | sensor | bevorzugter Wert, momentan unknown |

Persistente Helfer nicht durch initial-Werte beim Start überschreiben. Historische Initialisierung nur unknown → idle für vorhandene Texthelfer. Genaues vollständiges Helferinventar, weitere nicht-reparierte Helfer, Optionen und Entitätsverknüpfungen erfordern Live-Export.

## 8. WLED, Diagnose und bekannte Fehler

Sechs WLED-Controller, zuletzt Firmware 16.0.1, unterschiedliche Adressen, keine aktiven Presets/Playlists in der Momentaufnahme. Alle zwölf TX/RX-Schalter nach dem Isolationstest aus. Davor paarweise EIN/AUS mit Abständen 56 ms bzw. 30 ms; kein zugehöriger HA-Schaltbefehl im übermittelten Diagnoseausschnitt. Ein Controller hatte kurze Laufzeit (~16 min). Keine Beweise für UDP als Ursache; Neustart/Spannungsversorgung, Boot-Preset, Timer, externe HTTP/MQTT/Realtime-Steuerung, doppelte Integrationen oder gemeinsame Steuerung weiter untersuchen. Nicht blind Firmware flashen oder Geräte-Konfiguration löschen.

Diagnoseautomation: state-Trigger auf on/off für elf Zeitlimit-Ziele plus Bett; call_service-Events für light, homeassistant, scene, script, wled, switch; schreibt ausgewählte Ziel-, Kontext- und Benutzerinformationen als Warnung unter repairkit.lichtaudit, queued max 100, max_exceeded silent. Keine vollständige Netzwerkverkehrsaufzeichnung, Warteschlangenüberlauf möglich; keine Logeinträge als Beweis für Nichtvorhandensein eines Befehls interpretieren. Diagnosemodus liest bis 100 Lichtzustände aus 48 h Recorder sowie bis 150 aktuelle passende Logzeilen aus 24 h. WLED-Modus GET /json auf lokale Hosts mit Timeout, ohne Weiterleitung und ohne Zugangsdaten; Status, Version, Laufzeit, on, TX/RX, Preset/Playlist, mögliche doppelte Zuordnung. Diagnoseausgaben lokal aufbewahren.

## 9. Dashboard: Stromverbrauch und Batterien

Separater UI-Bereich, keine Kopplung an Licht-/Heizungsaktionen. Letzter Screenshot V11 zeigt sieben unterschiedliche W-Verbraucher samt 12h-Verlauf, drei Spalten. Native Gauge mit Zeiger, custom:auto-entities zur dynamischen Auswahl und custom:expander-card für einklappbare Sektionen. Skalen 0–<20 W: max25; 20–<80: max100; 80–<400: max500; 400–<800: max1000; 800–<2400: max3000; ab2400: max10000. Farbbänder relativ, keine physikalischen Überlastgrenzen. Duplikate zweier PC-Anzeigen ausfiltern; unbekannte/nicht verfügbare Werte separat statt 0 W. Batterien über device_class battery und Prozent, <=20 rot, >20 bis50 gelb, >50 grün (konkrete UI-Farbwerte anhand gespeicherter Version prüfen). Batterie-/weitere Sektionen nicht abschließend visuell abgenommen. WLED-Schätzstrom in mA nicht ohne bestätigte Versorgungsspannung in W umrechnen; VA, var, A, kWh und Prozent nicht als W behandeln. Leistungs-Snapshot ist keine Gesamtwohnungsleistung. Gespeicherte vollständige Dashboard-YAML und Ressourcen via Inventur erfassen.

## 10. Abnahmematrix

| Test | Erwartung | Status |
|---|---|---|
| Flur manuell AUS, frei, neue Bewegung, 2 %, Weiß, 90 s AUS | alle sechs | BESTANDEN 13.12. nach V2 |
| Küche Hauptlicht/Fallback/manuelle Freigabe/90 s Reset | 8 normale Tests bestanden, tatsächliche Fallback-Nichterreichbarkeit separat | teilweise bestätigt |
| Flur PC-Orientierung | 2 % weiß, keine manuelle Überschreibung | offen |
| Flur Nachtfilter | korrektes Betreten trotz Bewegung aus Nachbarraum | offen |
| Bad Tür/Bademodus/Spiegel/Taster | keine ungewollte Wiedereinschaltung | offen |
| WC Türzustandsautomat/90 s/Sperre | normale und Sonderfälle | offen |
| Manuelles EIN, AUS, Dimmen, Farbe, redundante Befehle | UI, Taster, Sprachsteuerung, externe Geräte getrennt | nur AUS Teiltests |
| 60/65/70 min, 11 Ziele | separater Zyklus, keine falschen Phasen, Schutz und Pushover | Timer zählen bestätigt; reale Ablaufprüfung offen |
| Alarmvorrang | normale Regeln blockieren und Szene korrekt wiederherstellen | offen |
| PC-Schutz/Nachtphasen | beide PCs, Schwellen, Abbruch, alle Ziele | offen |
| WLED nach TX/RX aus | keine fremden Schaltungen; bei Wiederholung Ursache erfassen | offen |
| Tado-Fensterzyklen in allen vier Räumen | 5 s aus, 30 s Wiederherstellung, Speicher idle | Schlafzimmer idle bestätigt; alle anderen Tests offen |
| Schlafzimmer unter 19 °C aus OFF | Ziel 21 °C bei Freigabe | offen |
| Kombinierte Temperatur und Sensorfehler | gültiger Sensor, kontrollierter Fallback | Reparatur offen |
| Lüfter folgt Heizen/Pause | on/off | historisch bestätigt |
| Lüfter manuell/Fenster/Neustart | gespeicherten Zustand erhalten | offen |
| Neustart und Restore | persistente Helfer, keine unerwünschten Einschaltungen | offen |
| Dashboard | alle Bereiche, Batterien, Offline-Sensoren | teilweise bestätigt |

## 11. Bekannte Restarbeiten und Versionsdisziplin

Keine Änderung an bestandener Flur-Bewegungslogik ohne neuen Befund. Offene Fehler nicht als erledigt markieren. Jede Änderung mit Datum, vorherigem SHA, betroffenen Automationen/Helfern, Grund, erwarteter Wirkung, realem Testergebnis und Rollback-Pfad dokumentieren. Vor jeder neuen Installation tatsächliche Konfiguration erfassen, lokale Vorschau prüfen, Backup erstellen, HA-Check durchführen. Kein Merge/Release ohne explizite Freigabe. Vollständiger privater Export ist Voraussetzung für eine lückenlose Einzelbeschreibung sämtlicher 41 Automationen; siehe [Inventur](inventory-and-recovery.md).

## 12. Neue Betreiberanforderungen – 15.12.2026 (Sollstand, noch nicht installiert)

Dieser Abschnitt hat für die nächste Revision Vorrang gegenüber widersprechenden historischen Zielwerten in den Abschnitten 3, 5 und 6. Er beschreibt Anforderungen, keine Änderung der Zielinstanz. Ungeklärte Einzelheiten vor der Umsetzung bestätigen. Die physisch bestandene normale Flursteuerung V2 bleibt bis zu einer gezielten Änderung erhalten.

### Flur: Zweikanal-Leuchte

Tuya-Deckenleuchte mit großem CCT-Panel (Warmweiß bis Kaltweiß) und umlaufendem RGB-LED-Streifen. Tagbetrieb: 100 % Warmweiß (exakter Kelvin-Wert noch zu bestätigen; bisher 2700 K als vorhandenes Warmweißprofil). Abendbetrieb: RGB-Reinweiß #FFFFFF. Ziel ist eine blendfreie Orientierung und sichere Sicht auf Tiere am Boden. Klarstellung des Betreibers: Flurlampe immer mit brightness_pct 100 einschalten, tagsüber wie abends und nachts. Die frühere 2-%-Nachtvorgabe ist für den neuen Sollstand ausdrücklich aufgehoben; sie bleibt ausschließlich als historisch installierter und getesteter V2-Stand dokumentiert. Vorgesehene Kanalwahl: tagsüber großes CCT-Panel warmweiß, abends/nachts ausschließlich RGB-Ring #FFFFFF; unabhängige Kanalsteuerbarkeit und tatsächliche Blendfreiheit vor Ort prüfen. Dies gilt auch für das PC-Orientierungslicht. Separat prüfen, ob die Integration Panel und Ring unabhängig schalten kann bzw. ob der Wechsel in den RGB-Modus das Panel tatsächlich abschaltet. Exakte Beginn-/Endzeit der Abendphase noch bestätigen. Normale 90-s-Abwesenheitsabschaltung und manueller Vorrang grundsätzlich beibehalten; separate PC-Orientierung benötigt definierte Priorität.

### PC-Abschaltung: Orientierung für acht Minuten

Anonymisierte Rollen PC A (erste genannte Person), PC B (zweite genannte Person). Unabhängige PC-Leistungssensoren; bisherige Schwellen >120 W bzw. <60 W mit 30 s stabiler AUS-Meldung sind Bestandswerte, tatsächliche Zustandsklassifikation vor Änderung prüfen.

| Konstellation laut Betreiber | Einschaltziele | Bett-LED-Bereich | Dauer |
|---|---|---|---|
| PC A wird ausgeschaltet, PC B ist nicht an | Flur, Bad, Bett | letzte 40 % | 8 min |
| PC B wird ausgeschaltet, PC A war nicht an | Schrank, Flur, Bad, Bett | erste 60 % | 8 min |
| Beide PCs an (wörtliche Vorgabe; tatsächlicher Auslösezeitpunkt noch offen) | Schrank, Flur, Bad, Bett | gesamtes Bett als naheliegende Interpretation, noch bestätigen | 8 min |

Zu klären: gemeinsamer Fall bei Abschalten des letzten PCs nach gemeinsamem Betrieb oder bereits bei beiden laufenden PCs; Erkennung einer gemeinsamen Nutzungssitzung trotz zeitversetztem Herunterfahren; Beginn und Verlängerung der 480-s-Frist; Verhalten bei erneutem PC-Start, Anwesenheit nach Ablauf und manueller Bedienung; individuelle Lichtprofile für Bad, Schrank und Bett; physische Segmentorientierung und tatsächliche LED-Anzahl. Keine Segmentgrenzen raten. Bestehende eigenständige PC-/Bett-/Nachtregeln auf Konflikte prüfen; keine doppelten Timer oder konkurrierenden Einschaltaktionen. Alarmvorrang erhalten.

### Schlafzimmer: Abend-Heizregelung und leiser Umluftbetrieb

Neue Temperaturvorgabe: abends bis maximal 23,00 °C heizen und halten; bisheriger automatischer Höchstwert 22 °C ist als alter Sollstand zu kennzeichnen. Klären, ob 23 °C der feste Abendsollwert ist oder nur die Obergrenze einer niedrigeren Regeltemperatur, welcher Sensor die Regelgröße bildet, wann Abendbetrieb endet und welcher Sollwert anschließend gilt. Fenster- und manuellen Schutz erhalten. Kein Dauerheizen unabhängig vom gemessenen Bedarf.

Einziger gekoppelter Xiaomi-Ventilator (Gerätefamilie p45): während tatsächlichen Heizbetriebs Gebläsestufe 1, akustische Signale AUS, Oszillation AUS. Bei Heizpause und geöffnetem Fenster AUS wie bisher, manuellen Vorrang beachten. Vor Umsetzung verfügbare Entitäten, Presets und exakte Abbildung der Stufe 1 prüfen; nicht blind Prozentwerte oder Gerätebefehle raten. Bei Tests Geräusch, Schwenkfunktion, tatsächliche Stufe und Wiederherstellung manueller Einstellungen getrennt abnehmen.

Status: Anforderungen erfasst, Detailentscheidungen ausstehend; keine Automation geändert, kein Core-Neustart, kein Release.

### 15.12.2026: SSH-Inventur und gezielter Flur-Patch vorbereitet

Neues lokales Skript mit getrennten Modi audit, preview-flur und apply-flur SHA256. Audit exportiert YAML-Definitionen, ausgewählte Konfigurationsdateien/Packages, Registry-Zuordnungen, Helfer/Dashboards und gespeicherte Traces; Live-API wird lesend versucht, Recorder dient als gekennzeichneter historischer Ersatz. SQLite nur lesend: 24 Stunden, Ausgangszustände, Zustands-/ausgewählte Attributänderungen, Automations-/Skript-/Service-Ereignisse soweit Recorder vorhanden, Kontextketten als Kandidaten (kein Kausalitätsbeweis). Pro Entität höchstens 5000 neueste Änderungen, Ereignisse höchstens 50000, gefiltertes aktuelles Core-Log höchstens 12000 Zeilen; Kürzungen und Teilausfälle werden kenntlich gemacht. Direkte lokale WLED-GET-Abfrage inklusive LED-Anzahl, Segmentgrenzen, Laufzeit, Sync und Preset. Privates ZIP wird stückweise über Guest-Agent auf den Virtualisierungshost übertragen und per Größe/SHA256 geprüft. Kein Schreibzugriff auf Automationen im Audit. ZIP kann vertrauliche Konfiguration enthalten und gehört nicht in das öffentliche Repository.

Flur-Patch ändert ausschließlich die zwei eindeutig erkannten V2-Profile (Bewegung und PC-Orientierung). Tag 100 % CCT-Warmweiß, 2700 K auf unterstützten Kelvin-Bereich begrenzt; Nacht 100 % RGB #FFFFFF, ohne helles CCT-Ersatzlicht. Bestehende Nachtzeitbedingung, Trigger, Besitz- und Schutzlogik unverändert. Bei fehlendem V2-Profil oder abweichendem Hash Abbruch; Sicherung, atomare Änderung, Konfigurationscheck, Rollback bei dessen Fehler, Core-Neustart nach Erfolg. Keine Behauptung, dass Tuya den physischen Ring separat schaltet; reale Kanalwahl muss abgenommen werden. Lokal Bash/Python-Syntax, V2-Profiltransformation, Wiederholbarkeit, Abbruch, unveränderte Fremdautomation und SQLite-Testexport geprüft; reale Ausführung offen. PC-480-s-Logik, 23-Grad-Heizung und leiser Lüfter bleiben bis zur Auswertung und Klärung der Gerätefähigkeiten unverändert. Kein Merge/Release.
