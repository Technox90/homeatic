# Home Assistant – Inventur, Abhängigkeiten und Wiederherstellung

Ergänzung zum [technischen Handbuch](technical-handbook.md) und zur [Reparaturhistorie](light-automation-repair.md). Stand 15.12.2026. **Letzter bestätigter Installationsstand: 41 YAML-Automationen nach V2 am 13.12.2026.** Die vollständige aktuelle Konfiguration wurde noch nicht übermittelt. Diese Datei darf nicht als vollständiger Konfigurationsdump bezeichnet werden.

## 1. Automationskatalog aus den vorhandenen Belegen

Status A = aktueller V2-Patch oder Audit mit konkreter Struktur; H = historische vollständige Definition bzw. dokumentierte Reparatur; N = Name/Referenz bekannt, vollständiger aktueller Ablauf fehlt. Abnahme steht gesondert im Handbuch. Historisches Inventar enthält nicht verfügbare Entitäten, deshalb darf aus der folgenden Sammlung nicht auf die genaue Anzahl oder Identität der heute geladenen Regeln geschlossen werden. Personenbezogene und gesundheitsbezogene Bezeichnungen bewusst neutralisiert.

| Funktion | Beleg | Trigger, Bedingungen, Aktionen bzw. fehlende Details |
|---|---|---|
| Arbeitszimmer PC-Licht | H | Leistung >120 W bzw. <60 W 30 s, Präsenz 300 s, Kontrolle 15 s, Besitz-/Alarmprüfung, Licht EIN/AUS |
| Kühlschrank Aus/Ein | N | Name belegt; Auslöser, Sperren, Verzögerung und tatsächliches Ziel fehlen |
| Bad Bademodus Sprachansage | N | Zweck belegt; genaue Bedingungen, Text und Ziel nicht vollständig vorliegend |
| Bad Bademodus automatisch beenden | N | Zweck belegt; Ende-Trigger und Zeitgrenze fehlen |
| Bad Bademodus Lichtbestätigung | H | Szenensicherung, Lichtbestätigung, Spiegel AUS, Szene wiederherstellen/löschen; vollständige aktuelle Verzweigungen fehlen |
| Bad Bewegungslicht | H | Bewegung/Erreichbarkeit/Neustart; 300 s frei, Tür- und Bademodus, Lichtbesitz |
| Bad Lampenschalter | H | Lokaler Taster steuert Badlicht/Spiegel; vollständige aktuelle Trigger/Bedingungen fehlen |
| Individuelle Ereignisbeleuchtung | H | Private Auslöser, Schwellen und Zuordnungen nicht öffentlich; genaue Beschreibung nur lokal |
| Flur intelligente Lichtsteuerung | A | Bewegung/Tür und bestehende Schutzbedingungen; 90 s frei; V2-Nachtprofil |
| Alarmbeleuchtung | H | Szenensicherung, Alarmlicht, vorherige Zustände restaurieren; genaue Alarmabläufe und private Zuordnungen nur lokal |
| Alarmansage | N | Auslöse-/Ansagebedingungen fehlen; private Zuordnungen nicht öffentlich |
| Alarmprüfung | N | Vollständige Definition fehlt |
| HA Backup/Neustart | N | Bezeichnung nennt 03:00; tatsächliche Backup-/Neustartkette exportieren |
| Türüberwachung Tierbereich | N | Name belegt; Zeitfenster und Benachrichtigung fehlen |
| Haustür geschlossen | N | Name belegt; Aktionen/Trigger nicht vollständig bekannt |
| Schlafzimmer Heizung | A | Fenster 5/30 s, Winter-Nachtregel, V2-OFF-Wiederanlauf, manuelle Sperre, Temperaturfallback |
| Küche Kaffeemaschinenbeleuchtung | N | Bestandsregel/Bezeichnung belegt; exakte Einschaltlogik nicht vorliegend; Zeitlimit separat |
| Küche intelligente Lichtsteuerung | H | Bewegung, Deckenlicht bevorzugt, Unterbau nur bei Nichterreichbarkeit, 90 s frei |
| Luftqualität Nachtmodus | N | Vollständige Trigger und Aktorprofil fehlen |
| Luftqualität Tagmodus | N | Vollständige Trigger und Aktorprofil fehlen |
| Matter automatische Updates | N | Vollständige Trigger und Sicherheitsbedingungen fehlen |
| Nachtabschaltung Sonnenuntergang speichern | N | Zeithelfer-Zweck belegt; genaue Umsetzung fehlt |
| PC-Aus-Regel | N | Historisch deaktiviert; aktueller Status/Definition fehlen |
| PC-Aus-Regel weiterer Arbeitsplatz | H | Historisch Leistungsabfall <150 W, Licht-AUS; exakte aktuelle Gerätezuordnung nur lokal |
| Proxmox nicht erreichbar | N | Überwachung belegt; Zeitgrenzen und Benachrichtigung fehlen |
| Schlafzimmer Bettbeleuchtung | H | Beide PC-Sensoren, 120/60 W, 30 s, 15 s Kontrolle, Alarm/Fehlerzustand; aktuelle vollständige Definition fehlt |
| Schlafzimmer Ventilator | H | Heizaktion, Ventilwert, Fenster, manuelle Freigabe und Wiederherstellung; Kopplung historisch bestätigt |
| Arbeitsplatz-Taster Lichtgruppe | H | Historischer Taster-Event, Toggle mehrerer Lampen; keine Änderung in V2 |
| Ladeerinnerung | N | Name belegt; genaue Geräte und Schwellen fehlen |
| Wassererkennung | N | Name belegt; Sensoren und Benachrichtigungsablauf fehlen |
| WC intelligente Lichtsteuerung | H | Innen-/Außenbewegung, Tür, Belegung, 90 s/30 s/3 min historisch, Neustart/Kontrolle, manuelle Sperre |
| Wohnung PC-Orientierung | A | Beide PCs <60 W für 30 s, Nacht, Alarm-/Besitzschutz; Flur 2 % weiß, weitere Ziele bestehend |
| Wohnung Sensorüberwachung | N | Vollständige überwachte Entitäten und Kriterien fehlen |
| Wohnung Sicherheitsabschaltung | A | Elf getrennte 60/65/70-Zweige, 30-s-Tick, Schutzbedingungen |
| Wohnzimmer Ventilator | N | Unverändert; genaue Regelung fehlt |
| Wohnzimmer Lampe | N | Bestandsregel belegt, genaue Trigger/Aktionen fehlen |
| Wohnung Nachtabschaltung | H | HA-Start, Morgenreset 05:00, PC-Scharfschaltung, Phasen, Abbruch, Besitz-/Anwesenheitswächter; aktiv im Audit |
| Manueller Lichtvorrang | A | Kontext-/Zustandserkennung und sieben Lichtwächter; V2 unberührt |
| Küche Heizung | A | Eigene Fenster-/Manuellregel, Tado V2-Rückmeldung |
| Bad Heizung | A | Eigene Fenster-/Manuellregel, Tado V2-Rückmeldung |
| Weiterer Raum Heizung | A | Eigene Fenster-/Manuellregel, Tado V2-Rückmeldung |
| Wohnung Lichtursachen-Protokoll | A | State und Service-Events, Kontextbezug, Warn-Log, V2 hinzugefügt |

Diese 42 bekannten Funktionsbezeichnungen aus unterschiedlichen Zeitpunkten sind **keine behauptete Liste der 41 aktuell installierten Automationsdatei-Einträge**. Ein Alias kann umbenannt worden sein, ältere Registry-Einträge können fehlen, und Bestandsregeln können ersetzt sein. Erst ein neuer Export liefert die belastbare ID-Liste. Unbekannte Regeln bleiben unangetastet.

## 2. Abhängigkeiten und Konfliktprüfung

| Schreibziel | Bekannte konkurrierende Quellen | Schutz / Prüfansatz |
|---|---|---|
| Flur | Bewegung, PC-Orientierung, Alarmbeleuchtung, Nachtabschaltung, Zeitlimit, externe Bedienung | Gleiche Nachtprofile, globaler Alarmwächter, Lichtbesitz; bei abweichender Helligkeit Service-Kontext prüfen |
| Küche Decke/Unterbau | Bewegungsregel, Nachtabschaltung, Zeitlimit, externe Steuerung | Zielwahl separat, zwei unabhängige Zeitlimits, gemeinsamer normaler Besitz darf nicht überschrieben werden |
| Badlicht/Spiegel | Bewegung, Taster, Bademodus, Alarm, Nachtabschaltung, Zeitlimit | Tür-/Bademodus, Szenenwiederherstellung, Spiegel nicht im V2-Limit |
| WC | Tür-/Belegungsregel, Nachtabschaltung, Zeitlimit, manuell | Expliziter Sperrhelfer, innen/außen frei, Belegung |
| Esszimmer Regal/Schrank | PC-Orientierung (Schrank), Alarm (Schrank), Nachtabschaltung, Zeitlimit, WLED extern | Je Ziel eigener Timer, keine neue EIN-Aktion durch Zeitlimit, WLED-GET und Service-/State-Korrelation |
| Bett | PC-Bettregel, PC-Orientierung, Alarm, manuell | Ursachenprotokoll; eigenständiges Zeitlimit fehlt |
| PC-Dekolicht | Taster, PC-/individuelle Ereignisregeln, Alarm, Nachtabschaltung, WLED extern | PC-Leistungs-Schutz und eigener Zeitlimit-Zweig |
| Kaffee-Deko | Maschinenregel, Nachtabschaltung, WLED extern, Zeitlimit | Gerätebetrieb und Küchenanwesenheit schützen |
| Tado je Raum | Native Zeitpläne, Fensterregel, Benutzer, mögliche externe Steuerung | Persistenter Speicher, Kontext-/Sollwert-Erwartung, explizite manuelle Freigabe |
| Schlafzimmerlüfter | Heizkopplung, Fenster, manuell | Nur tatsächlicher Heizbetrieb; eigener manueller Sperrhelfer |
| System | Backup/Neustart, Matter-Updates, Integrationsverfügbarkeit | Reale Zustandswiederherstellung und Verfügbarkeit nach Neustart prüfen |

Bei vollständigem Export alle statischen entity_id/device_id/area_id/label_id-Referenzen sowie dynamische Templates, Szenen, Skriptaufrufe und Blueprint-Instanzen prüfen. Ein statischer Referenzscan beweist keine vollständige Abhängigkeitserfassung. Gerätegruppen, externe Controller und Alexa-Routinen zusätzlich außerhalb der YAML-Definitionen erfassen.

## 3. Vollständiger privater Ist-Export

Die lokale Inventur muss mindestens enthalten:

- Jede aktuelle YAML-Automation mit ID, Alias, Beschreibung, mode, max, initial_state, Triggern, Bedingungen, Aktionen, Variablen und verschachtelten Choose/Repeat/Wait/Stop-Zweigen.
- Konfigurationsdateien, Packages, Skripte, Szenen, Templates, Blueprints und Dashboard-YAML, soweit in /config gespeichert.
- Helferdefinitionen und Optionen, Entitäts-/Geräte-/Bereichszuordnung, UI-Dashboarddefinitionen und Ressourcen.
- Aktuelle Helferzustände, reale Trace-/Recorder-Daten und extern gespeicherte Steuerungen separat (nicht Bestandteil eines reinen YAML-Exports).
- Versionsstand, Inventurzeit, SHA256 je Datei und Soll-/Ist-Vergleich.
- Backup und Restore-Verfahren; keine geheime Konfiguration, privaten IDs oder personenbezogene Daten in öffentliche Dokumentation übernehmen.

Der folgende rein lokale Aufruf erfasst die vollständigen YAML-Definitionen und erzeugt eine Inventurdatei im Container. Er startet Home Assistant nicht neu und ändert keine Automation. Er benötigt den Proxmox-Host, eine laufende HA-VM und den Guest-Agent. Die Ausgabe ist vertraulich. VM-ID durch den eigenen Wert ersetzen.

```bash
VMID=101
qm guest exec "$VMID" --timeout 120 -- docker exec homeassistant python -c '
from pathlib import Path
from datetime import datetime
import hashlib, json, yaml, zipfile

root = Path("/config")
source = root / "automations.yaml"
raw = source.read_bytes()
data = yaml.safe_load(raw)
if not isinstance(data, list):
    raise SystemExit("Unerwartetes Automationsformat")
stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
dest = root / ("ha-inventur-privat-" + stamp + ".zip")
summary = []
for i, a in enumerate(data, 1):
    if not isinstance(a, dict):
        raise SystemExit("Unerwarteter Eintrag")
    summary.append({
        "number": i, "id": str(a.get("id","")),
        "alias": a.get("alias",""), "mode": a.get("mode","single"),
        "initial_state": a.get("initial_state"),
        "triggers": a.get("triggers", a.get("trigger", [])),
        "conditions": a.get("conditions", a.get("condition", [])),
        "actions": a.get("actions", a.get("action", [])),
    })
with zipfile.ZipFile(dest, "x", zipfile.ZIP_DEFLATED) as z:
    z.write(source, "automations.yaml")
    z.writestr("inventar.json", json.dumps(summary, ensure_ascii=False, indent=2, default=str))
    z.writestr("sha256.txt", hashlib.sha256(raw).hexdigest()+"  automations.yaml\n")
    for i, a in enumerate(data,1):
        z.writestr("automationen/%03d.yaml" % i,
                   yaml.safe_dump(a, allow_unicode=True, sort_keys=False))
    for name in ("configuration.yaml","scripts.yaml","scenes.yaml","templates.yaml"):
        p=root/name
        if p.is_file(): z.write(p,name)
    for folder in ("packages","blueprints"):
        p=root/folder
        if p.is_dir():
            for f in p.rglob("*.yaml"):
                if f.is_file() and not f.is_symlink() and f.name != "secrets.yaml":
                    z.write(f,str(f.relative_to(root)))
    storage=root/".storage"
    for p in storage.iterdir():
        if p.is_file() and (p.name.startswith(("input_", "lovelace")) or
                            p.name in ("core.entity_registry","core.device_registry","core.area_registry","core.label_registry","timer","counter","schedule","template")):
            z.write(p,str(p.relative_to(root)))
dest.chmod(0o600)
print("AUTOMATIONEN:",len(data))
print("SHA256:",hashlib.sha256(raw).hexdigest())
print("PRIVATES ARCHIV:",dest)
'
```

Dieser Beispiel-Export enthält **keine** absichtlich gesammelten Zugangsdaten, keine Core-Konfigurationseinträge, keine Authentifizierungsdateien und keine Recorder-Datenbank. YAML-Dateien, Registry und Dashboards können dennoch sensible Werte enthalten. Nicht unverändert öffentlich hochladen. Der Export erfasst bekannte Standardpfade; abweichende Includes, zusätzliche Speicherorte, Integrationsoptionen, aktuelle Zustände, externe WLED-Konfigurationen, Alexa-Routinen und nicht dateibasierte Inhalte fehlen ggf. Vollständigkeit mit der tatsächlichen Konfiguration abgleichen. Dieser Befehl wurde als Dokumentationsbeispiel erstellt, nicht auf der Zielinstanz ausgeführt.

## 4. Wiederherstellung und Betrieb

### Vor Änderungen
1. Über die HA-Backup-Funktion vollständige Sicherung der Installation inklusive benötigter Add-ons erstellen und extern geschützt ablegen; Wiederherstellungsschlüssel sicher sichern.
2. Aktuellen privaten Inventur-Export erzeugen, Datei-Hashes festhalten; Backup muss zu genau diesem Installationsstand passen.
3. Bestehende Automationen und Helfer nicht aufgrund eines alten Inventars ersetzen. Preview mit der tatsächlichen Konfiguration vergleichen.
4. V2-Patch verlangt laufende VM, identifizierbares verwaltetes Package, eindeutige IDs/Entitäten und passenden Ausgangs-SHA. Erwartete Struktur prüfen; übrige Regeln unverändert. Backup beider betroffener Dateien in einem zeitgestempelten Verzeichnis; atomare Schreibvorgänge; vollständiger HA-Konfigurationscheck; bei Fehler Rücksicherung vor Neustart.
5. Nur nach erfolgreichem Check Core neu starten. V2-Installationsausgabe REPAIR_OK dokumentiert; die danach gestartete Core-Neustartaktion war erfolgreich. Keine Installationswiederholung auf unveränderten Stand erzwingen.

### Rollback
- Vollständige HA-Sicherung über die unterstützte Backup-Wiederherstellung einspielen, wenn Integrations-/Registry-/Systemzustand betroffen ist.
- Bei reinem V2-YAML-Problem vorhandenes zeitgestempeltes Backup der beiden Dateien verwenden. Vorher aktuellen fehlerhaften Zustand sichern, Sicherungsdateien und relative Pfade prüfen, Änderungen seit Backup berücksichtigen. Keine einzelne Datei blind überschreiben, wenn sie zu einem anderen Package-Stand gehört. Anschließend Konfigurationscheck, erst bei Erfolg Core-Neustart, Live-Abnahme. V2 hat automatischen Rollback beim Konfigurationscheck-Fehler, aber keinen eigenständigen CLI-Modus rollback; nicht als solchen dokumentieren.
- Private vollständige Sicherung ist für Neuinstallation erforderlich; anonymisierte YAML-Beispiele sind kein installierbares Komplettsystem.
- Nach Restore: Gerät/Entitätszuordnung, Integrationsverfügbarkeit, Helferzustände, Fenster-/Alarmschutz, manuelle Sperren, Timer und physische Schaltvorgänge prüfen. Keine echten Sensorzustände für Tests fälschen.

## 5. Dokumentationsstandard für zukünftige Änderungen

Pro Automation: ID und Name (privat), Zweck, Version und Quelle, Trigger einschließlich Entprellung/for, sämtliche Bedingungen samt Priorität, Aktionen inklusive Verzweigungen und Fehlerrückfall, verwendete Helfer und deren persistente Formate, Modus/Parallelität, Zeitgrenzen, Abhängigkeiten und konkurrierende Schreibquellen, Verhalten bei unavailable und Neustart, reale Tests, offene Risiken und Rollback.

Pro Änderung: Zeitpunkt, Ausgangs- und Zielstand, Dateihashes, betroffene IDs, Fehlerursache oder klar gekennzeichneter Verdacht, alter/neuer Ablauf, Backup, Installation, tatsächlich gemessene Resultate, ausstehende Tests. Historische Einträge nicht überschreiben; aktuelles Handbuch bei abgelösten Regeln aktualisieren. Persönliche Informationen ausschließlich lokal, öffentliche Dokumentation nur neutralisiert. Keine Freigabe eines Release oder Merge ohne ausdrückliche Zustimmung.
