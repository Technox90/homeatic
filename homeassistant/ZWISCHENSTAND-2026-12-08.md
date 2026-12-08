# Home Assistant – Entwicklungszwischenstand 08.12.2026

Status: Arbeitsstand, kein Release, keine automatische Installation. Dieses Dokument enthält bewusst abstrahierte Konfigurationsdetails. Es ist kein vollständiges Backup der laufenden Home-Assistant-Instanz und keine direkt installierbare YAML-Datei. Private Gerätekennungen, Einsatzdaten, Zugangsdaten, Netzwerkadressen, persönliche Kalenderinhalte und personenbezogene Bezeichnungen bleiben lokal.

## Ziel und Vorgehen

Bestehende Automationen raumweise konsolidieren; überlappende Schaltbefehle vermeiden, überflüssige Automationen entfernen, vorhandene Funktion erhalten. Keine Kameras als Bewegungsmelder. Medizinische Warnungen unabhängig von allgemeinen Lichtautomationen erhalten. Lokale Konfigurationssicherungen vor Änderungen erstellen; YAML und Home Assistant Core-Konfiguration prüfen. Änderungen erst nach ausdrücklicher Freigabe produktiv veröffentlichen.

Stand: 34 ursprüngliche, 28 aktuell konfigurierte Automationen, ein verbleibendes Skript statt drei; zehn von zwölf Arbeitsbereichen bearbeitet, Skriptbereinigung erfolgreich. Core-Konfigurationsprüfung nach der letzten Änderung erfolgreich. Letzter Neustart noch nicht bestätigt; praktische Tests und abschließende Konfliktprüfung offen.

## PC-Leistung: verbindlicher neuer Sollwert

Beide PCs: aktiv bei >120 W; bestehende Inaktivitätsschwelle <60 W mit 30 Sekunden Bestätigung zunächst beibehalten. Zwischenbereich hält den zuletzt bestätigten Zustand; unbekannte/nicht numerische Messwerte nicht als ausgeschalteten PC interpretieren. Die zentrale Abschaltung wurde auf >120 W aktualisiert; Aktivität muss dort 10 Sekunden bestätigt sein. Keine automatische Abschaltung der PC-Steckdosen.

## Bearbeitete Bereiche

### Flur
Eine intelligente Lichtsteuerung mit zwei Präsenz-/Bewegungssensoren und Haustürkontakt, statt konkurrierender Ein-/Aus-Automationen. Automatisches Einschalten nur bei geeigneten Auslösern; Helligkeitsprofile Tag 25 %, Nacht 100 %; Nachtbeginn derzeit 22 Uhr, Nachtende frühestens 06 Uhr beziehungsweise 30 Minuten nach Sonnenaufgang. Ausschalten nach zwei Minuten ohne Bewegung; vorhandene manuelle Lichtzustände berücksichtigen. Separaten alten Tür-zu-Auslöser bei abschließender Konfliktprüfung untersuchen.

### WC
Eine Lichtsteuerung mit Türkontakt und Innen-/Außenpräsenz, Belegungsstatus und manueller Sperre. Warmweiß 2700 K; Tag wetterabhängig 30–50 %, Abend 40 %, Nacht 25 %. Verlassen bei geschlossener Tür und bestätigter freier Präsenz: 90 s; offene Tür ohne Präsenz: 180 s. Manuelle Sperre nach 10 Minuten zurücksetzen. Kein Kameraauslöser.

### Küche
Präsenzgesteuerte Beleuchtung: Tag 100 %, ab einer Stunde vor Sonnenuntergang 50 %, um 22 Uhr aus; keine nächtliche automatische Einschaltung bis mindestens 06 Uhr bzw. Sonnenaufgang +30 min. Ausschalten nach fünf Minuten ohne Präsenz. Manuelle Änderungen nicht unnötig überschreiben. Morgenübergang und Priorität der Sicherheitsabschaltung noch praktisch prüfen.

### Badezimmer
Manuelle Beleuchtung; Präsenzschutz in zentraler Nachtabschaltung ergänzt. Keine zusätzliche Bewegungsautomation. Raum und Spiegel bei Schutzmodus/Präsenz berücksichtigen. Unabhängige Sicherheitsabschaltung nach langer Inaktivität.

### Sicherheitsabschaltung
Eine gemeinsame Überwachung für Küche, WC, Bad: nach 60 min ohne Präsenz ausschalten, nach 5 min erneut versuchen, weitere 5 min später Fehler melden; Präsenz und Alarmvorrang beachten. Benachrichtigung einmal pro Fehler vorgesehen. Fehlerpfade und Konkurrenzverhalten noch prüfen.

### Kaffeemaschine
WLED-Fortschritt über drei Controller, insgesamt 254 LEDs. Nach erfolgreicher Zubereitung 10 s Grün, danach 5 min Warmweiß an der Kaffeemaschine; andere beteiligte LED-Gruppen auf vorherigen Zustand zurücksetzen. Abendprofil Glitter/Rainbow, Tages-/Auszustand beachten. Manuelle Übersteuerung und Alarmvorrang vorgesehen. Praktischer Zyklustest, WLED-Synchronisationskonfiguration und Wiederherstellung komplexer Effekte offen.

### Heizung
Zentrale Fenster- und Temperatursteuerung für vier Räume. Fenster offen 5 s: Sollwert 14 °C; geschlossen 30 s: Zeitplan wiederherstellen. Sommer Mai–September: maximal 18 °C. Winter: Schlafzimmer max. 22 °C; übrige Räume nach Zeitplan. Unbekannte Fensterzustände nicht als geschlossen behandeln. Fehlermeldung nach 5 min vorgesehen.
Schlafzimmer: Winter-Nachtzyklus ab Sonnenuntergang bis 08 Uhr; unter 19 °C auf 21 °C heizen, ab 21 °C auf 19 °C zurücksetzen. Ventilator während Heizphase und fünf Minuten danach; Sommer ab 23 °C an, unter 19 °C aus. Fenster-/Heizzyklus und Ventilatornachlauf praktisch prüfen.

### Wohnzimmer-Ventilator
Getrennt vom Schlafzimmer und Luftreiniger. Nur aktive Steckdose des Heizkörper-Ventilators ansteuern. Winter Oktober–April: <=18 °C nach 60 s an, >=26 °C nach 120 s aus; Sommer ab 23 °C an, unter 19 °C aus. Hysterese, manuelle Übersteuerung, Wiederholungsversuche und Fehlerüberwachung. Raumtemperatursensor verwenden; keine Heizkörpertemperaturmessung vorhanden. Schwellen praktisch noch nicht getestet.

### GroupAlarm (ergänzende Alarmierung)
Drei Automationen: Einsatzprüfung, Alarmbeleuchtung, Einsatzdurchsage. Startschutz, frische Einsatzdaten und Deduplizierung; keine neue Alarmaktion allein beim bestätigten Neustart. Keine Sirenen. iPhone-Benachrichtigung und individuelle Alexa-Durchsagen Tag/Nacht, maximal 30 % gemeldete Lautstärke; ursprüngliche Lautstärke anschließend wiederherstellen. Keine doppelte Gruppenansprache. Nicht erreichbare Geräte überspringen. Nur bei Dunkelheit Alarmbeleuchtung: 30 s Rot, native Blinkeffekte nur bei unterstützten Geräten; übrige Lampen dauerhaft rot. Danach fünf Minuten Einsatzbeleuchtung, grün am Bett, goldorange an einer LED-Gruppe, warmweiß 2700 K in Flur, Bad, Arbeitszimmer. PC-Schreibtischbeleuchtung im Wohnzimmer nach 30 s auf vorherigen Zustand zurücksetzen. Zeitbegrenzte Lichtverriegelung, Präsenzschutz am Ende. Kalenderunterdrückung nur bei eindeutig auswertbaren Terminen; aktuelle Kalenderdaten unvollständig. Kein vollständiger Alarmtest durchgeführt. Neustart während aktiver Sequenz kann temporäre Snapshots verlieren; Lautstärkewiederherstellung bei Verbindungsfehlern nicht garantiert. Ergänzendes System, kein Ersatz für die offizielle Alarmierung; echte Meldungen können durch Startschutz oder unvollständige Einsatzdaten unterdrückt werden. Vertraulichkeit externer Sprachdienste beachten.

### Infrastruktur
Proxmox-Gastagent-Kommunikationsüberwachung mit systemd-Timer eingerichtet, ca. 60 s Intervall; separater, lokal begrenzter Reparaturweg; keine VM- oder Core-Neustarts durch Watchdog. Regelmäßige Prüfungen und Autostart-Konfiguration bestätigt. Vollständigen Ausfall und Verhalten nach HAOS-Neustart noch praktisch testen. Keine Zugangsdaten oder sicherheitsrelevanten lokalen Pfade in diesem öffentlichen Repository.

## Arbeitszimmer – installiert

Deckenlampe, Heizung, Aqara FP300 Präsenzsensor, Fenster- und Türkontakt, PC-Leistungsmessung. Keine automatische Einschaltung durch Präsenz. Erst nach erkanntem PC-Betrieb >120 W und anschließend <60 W für 30 Sekunden wird bei ausgeschalteter Lampe 50 % Warmweiß 2700 K aktiviert. Bereits eingeschaltete Lampe behält ihre Einstellungen. Nachlauf mindestens fünf Minuten und mindestens fünf Minuten ohne Präsenz; manuelles Ausschalten beendet Nachlauf, erneute Aktivität hebt ihn auf. GroupAlarm-Vorrang, kein Lichtstart allein durch Neustart. Aus zentraler Abschaltliste entfernt, Heizung unverändert. Praktischer PC-Zyklus noch nicht getestet. Stromverbrauch ist nur eine Näherung für den Betriebszustand.

## Zentrale Nachtabschaltung – installiert

Bestehende Automations-ID und Dashboard-Helfer erhalten; 19 Schaltziele, drei Phasen sofort / nach 2 / nach 7 Minuten. Zeitfenster 21–05 Uhr, Scharfstellung durch mindestens einen PC >120 W für zehn Sekunden, Abschaltung nach beiden PCs <60 W für 30 Sekunden. Neustartschutz, Abbruch bei Alarm, ungültigen Leistungswerten, erneuter Leistung >=60 W oder Sperrmodus. Nach Abbruch neue Scharfstellung erforderlich. Keine PC-Steckdosenabschaltung. Raum muss mindestens 60 Sekunden frei sein; unbekannte Präsenz schützt ebenfalls. Geschützte Ziele überspringen, nicht als Schaltfehler melden; keine erzwungene spätere Abschaltung. Drei Schaltversuche, fünf Sekunden Kontrollzeit, Pushover bei verbleibenden Fehlern. Eigenständige Flur-, Küchen- und Arbeitszimmerbeleuchtung aus Abschaltliste entfernt, nicht registriertes Tablet-Ziel entfernt. Wandflagge zu Beginn nur bei freigegebenem Raumschutz einschalten. Badezimmer-Schutzmodus bleibt. Medizinische Warnsequenz unverändert, betroffene PC-Leuchten während laufender Warnung bei zentraler Abschaltung geschützt. Kaffee-Hold bei Nachtabschaltung nur wenn Maschine seit mindestens 330 Sekunden ausgeschaltet und Betriebszustand eindeutig; laufende Zubereitung schützen. Konfigurationsprüfung erfolgreich; Core-Neustart angestoßen; reale Sequenz und tatsächliche Schutzwirkung noch nicht getestet.

## Skripte und Helfer – teilweise bereinigt

Zwei alte WLED-Skripte und deren nicht mehr referenzierter REST-Command entfernt. Allgemeines Benachrichtigungsskript und aktiver Kaffee-Shell-Command erhalten. Core-Konfigurationsprüfung nach Bereinigung erfolgreich. Lokale Dateisicherungen vorhanden. 24 Registry-Automationsentitäten ohne passende YAML-ID und ein nicht direkt referenzierter Helfer gefunden; bewusst nicht aus laufendem Speicher gelöscht. Sonnenuntergangs-Helfer weiter im Dashboard referenziert und erhalten.

## Offene Arbeiten

1. Laufzeitstatus nach letztem Core-Neustart bestätigen, insbesondere Startschutz und GroupAlarm.
2. Alte Registry-Entitäten über unterstützte Oberfläche prüfen und gegebenenfalls löschen; dynamische, externe und Dashboard-Referenzen berücksichtigen. Keine direkte Manipulation der laufenden Registry.
3. Konfliktprüfung einschließlich Geräte-/Raumzielen, dynamischen Zielen, medizinischer Warnung, Kaffee-WLED, Gruppensteuerung und manueller Bedienung. Insbesondere direkte PC-Abschaltautomation, alter Haustür-Auslöser, WLED-Wiederherstellung und Wechselwirkungen zwischen medizinischer Warnung und Alarmbeleuchtung prüfen.
4. Praktische Tests aller bearbeiteten Abläufe, keine echte Alarmierung als spontanen Test auslösen. Schwellenwerte anhand realer PC-Leistung bestätigen. Konfigurationsprüfung ersetzt keinen Funktionstest.
5. Neues lokales vollständiges Backup nach Abschluss; weiterhin kein produktiver Merge oder Release ohne Freigabe.

## Abgrenzung

Dies ist ein dokumentierter Zwischenstand aus der Entwicklungsarbeit, keine Kopie des tatsächlichen lokalen Dateisystems. Lokale YAML-Dateien, Python-Skripte, dynamische Szenen und Helferzustände sind hier nicht vollständig gesichert. Für eine Wiederherstellung sind die lokalen Home-Assistant-Sicherungen erforderlich. Kein Merge, kein Release und keine Änderung am produktiven Installer.
