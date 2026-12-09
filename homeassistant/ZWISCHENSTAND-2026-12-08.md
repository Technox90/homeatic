# Home Assistant – Entwicklungszwischenstand 08.–09.12.2026

Status: Arbeitsstand, kein Release, keine automatische Installation. Dieses Dokument enthält bewusst abstrahierte Konfigurationsdetails. Es ist kein vollständiges Backup der laufenden Home-Assistant-Instanz und keine direkt installierbare YAML-Datei. Private Gerätekennungen, Einsatzdaten, Zugangsdaten, Netzwerkadressen, persönliche Kalenderinhalte und personenbezogene Bezeichnungen bleiben lokal.

## Stream Deck – dynamische PC-Leistungstachos (09.12.2026)

Status: Installation und Anzeige beider PC-Tachos in der finalen Version vom Nutzer als funktionierend bestätigt.

- Home Assistant Custom Icons v1.0.1 manuell aus dem Upstream-Release installiert; Core-Check und Core-Neustart erfolgreich. Lokale Symbolsammlung `local:` aktiviert. Zusätzliche Symbolsammlungen nicht erforderlich.
- Vorhandenes Home-Assistant-Plugin für Stream Deck weiterverwendet, Aktion Entity (generic), Symbolquelle Home Assistant. Kein separates Plugin entwickelt.
- Zwei Template-Sensoren übernehmen die jeweiligen PC-Leistungswerte in Watt, auf ganze Watt gerundet. Verfügbarkeit an numerischen Quellwert gekoppelt. Ursprüngliche Leistungssensoren und PC-Automationen unverändert.
- Gemeinsame finale SVG-Symbolserie: `local:streamdeck-pc1200-0000` bis `local:streamdeck-pc1200-1200` in 10-W-Schritten (121 Symbole). Halbkreis mit weißem Zeiger und dunkler Kontur, Grün #43A047 von 0 bis 400 W, Orange #FFAA00 oberhalb 400 bis unter 900 W, Rot #E53935 ab 900 W. Maximaler Skalenwert 1200 W. Angezeigter numerischer Messwert bleibt vom begrenzten, gerundeten Zeigerwert unabhängig.
- Beide PC-Sensoren verwenden dieselbe Symbolserie; Zeigerposition auf 0–1200 W begrenzt und auf nächste 10 W gerundet. Keine doppelte Symbolsammlung für den zweiten PC erforderlich.
- Neue Symbolnamen zur Vermeidung alter Plugin-Cache-Einträge; vorherige Symbole vorerst als Rückfallmöglichkeit erhalten. Konfigurationssicherung und Core-Check mit Rückfall bei Fehler im Installationsblock vorgesehen. Nach Erzeugung Custom Icons neu laden, Browser aktualisieren und Template-Entitäten neu laden; kein weiterer Core-Neustart für die Skalenänderung erforderlich.
- Der Nutzer bestätigte die finale Anzeige. Ein separater Messwert-/Grenzwerttest aller 121 Positionen und die Prüfung nach einem späteren Neustart wurden nicht dokumentiert.
- Entwicklungsdokumentation, kein vollständiger Export der lokalen SVG-/YAML-Dateien und kein Release. Persönliche Sensorbezeichnungen und Netzwerkdaten verbleiben lokal.

## Badezimmer – Matter-Taster, Bademodus und Alexa (09.12.2026)

Status: Matter-Taster eingebunden; zwei Event-Entitäten mit `multi_press_1`, `multi_press_2`, `long_press` und `long_release` durch Nutzerabfrage bestätigt. Die nachfolgenden Installationsblöcke wurden bereitgestellt; deren Ausführung, abschließender Core-Check, Neuladen und praktische Funktionstests sind noch nicht bestätigt.

### Bedienung und Lichtschutz

- Obere Taste kurz: Deckenlicht und Spiegelschrank gemeinsam ein-/ausschalten. Ist mindestens eine Leuchte an, werden beide ausgeschaltet.
- Obere Taste lang: nur Deckenlicht dimmen, Richtung bei erneutem Halten wechseln, an den Endpunkten umkehren. 5–100 %, Schritte von 5 %, 350 ms Intervall, 200 ms Übergang; Loslassen beendet den Dimmvorgang. Maximal 30 Schritte als Begrenzung bei verlorenem Loslassereignis. Doppelklick unbelegt.
- Untere Taste kurz: Bademodus umschalten. Zusätzlich virtuelle Schalterfreigabe für Alexa vorgesehen; Erkennung per Sprachbefehl bisher nicht bestätigt. Lokale Tasterbedienung unabhängig von der Sprachsteuerung.
- Aktiver Bademodus schützt Deckenlicht und Spiegel in zentraler Nachtabschaltung und Sicherheitsabschaltung; kein Zeitlimit. Spiegelschrank bei Aktivierung ausschalten, Deckenlicht bleibt an. Manuelle Farb- und Helligkeitsänderungen bleiben möglich. Schutz durch Einbindung des Helfers in die bestehenden Schutzlisten; Live-Schutzprüfung noch erforderlich.
- Automatischer Reset, sobald beide Leuchten eindeutig aus sind; unbekannte/nicht verfügbare Zustände nicht als aus interpretieren. Beim automatischen Reset kein erneutes Einschalten für Lichtbestätigung. Während GroupAlarm keine Reset-/Bestätigungsaktion; Alarmvorrang erhalten. Wiederaufnahme nach Ende einer Alarmsequenz und Neustart-Sonderfälle noch prüfen.

### Optische und akustische Bestätigung

- Aktivierung: zweimal Blau; manuelle Deaktivierung: zweimal Rot. Je 600 ms Farbimpuls bei 50 % Helligkeit, 400 ms Pause. Temporäre Szene zur Wiederherstellung vorheriger Farbe und Helligkeit; keine absichtliche Lichtaktivierung bei ausgeschalteter Deckenleuchte. Verhalten bei konkurrierender manueller Bedienung, schnellen Wechseln und Alarmstart praktisch prüfen.
- Separate Alexa-Sprachautomation für beide Zustandswechsel, auch für den automatischen Reset nach Ausschalten beider Leuchten. Texte: „Bademodus ist aktiv.“ und „Bademodus ist inaktiv.“ Lautstärke 20 % (Stufe 2), 800 ms Verzögerung nach Lautstärkeänderung, normale Sprachausgabe ohne zusätzlichen Ansageton vorgesehen. Lautstärke bleibt anschließend bei 20 %. Keine Ansage bei aktivem GroupAlarm. Ziel ist der aktuelle Badezimmerlautsprecher; passende aktive Speak-Entität über dessen Registry-Gerätezuordnung ermitteln. Kein Versand an eine Lautsprechergruppe. Verfügbarkeit, korrekte Zuordnung, tatsächliche Lautstärke und Ansagetyp noch praktisch bestätigen.
- Beschriftung für den Brother PT-P750W: schwarze leuchtende Glühlampe mit Strahlen für obere Taste, Badewannen-Piktogramm für untere Taste, PNG mit transparentem Hintergrund.
- Erwarteter Stand nach allen vorgesehenen Erweiterungen: 34 Automationen, zwei zusätzliche Bademodus-/Dimmrichtungshelfer. Kein bestätigter Ist-Stand. Lokale Sicherungen vor Änderungen und Core-Prüfung vorgesehen; bei Fehler Wiederherstellung gemäß Installationsblock. Keine produktive Veröffentlichung.

## Sammelreparatur – 09.12.2026, ab 18:09 MEZ

- Vollständiges lokales Backup aus dem Abschlussdurchlauf bestätigt: 750100480 Bytes (715,35 MiB), zehn Add-ons, Core-Konfiguration einschließlich Datenbank. Backup unverschlüsselt; Zugriff schützen. Wiederherstellung nicht getestet. Sicherungszeitpunkt vor der Sammelreparatur.
- Live-Referenzprüfung: 33 der 34 ausgewählten Entitäten fehlten, eine war verfügbar. Anschließend aktuelle Entitätsnamen und Raumzuordnungen ermittelt.
- Sammelreparatur erfolgreich ausgeführt: 20 unterschiedliche Entitäts-IDs ersetzt, 71 Referenzen in `automations.yaml`, `configuration.yaml` und `templates.yaml` korrigiert. Lokale Dateisicherung vor Änderung, YAML-Prüfung und Core-Check erfolgreich. Neuladen der YAML-Konfiguration vom Nutzer bestätigt. Anzahl und IDs der 30 Automationen erhalten.
- Korrekturen betreffen insbesondere Bad- und Arbeitszimmerbeleuchtung, Küchenunterbau, Wohnzimmer-Leuchtband, Stehlampen- und Vitrinensteckdosen, Bewegungsmelder in Ess- und Wohnzimmer, Heizungs- und Raumtemperaturreferenzen, Systemmonitor sowie Wetterentität. Die Zuordnung ersetzt alte Referenzen, beweist aber noch nicht die tatsächliche Funktion; insbesondere Leuchtband-Verfügbarkeit, kombinierte Temperaturberechnung, Sensorwerte und Schaltabläufe im Betrieb prüfen.
- Vorhandene Schutz- und Prioritätslogik wurde nicht absichtlich umgebaut. Zusätzliche Warnbeleuchtung bleibt konfiguriert; die neuen WLED-Hauptentitäten waren bereits zuvor eingetragen. Eine alte RGB-Entität bleibt offen; kein vollständiger Funktionstest der Warnsequenz. Keine Änderungen an externen medizinischen Systemen durch diese Sammelreparatur dokumentiert.
- Weiterhin offen: 13 der zuvor als fehlend identifizierten Entitäts-IDs wurden nicht durch diese Reparatur ersetzt; darunter Kalender, Kameras, RGB-Leuchte, Ventilatorsteckdose, Temperatur-/Batterieanzeigen und deaktivierte Medienentität. Keine automatische Registry-Bereinigung oder Änderung der WLED-Startparameter. Dashboard-Referenzen wurden nicht im Sammelbefehl bearbeitet. Neues vollständiges Backup nach Sammelreparatur und Laufzeittests noch nicht bestätigt.
- Entwicklungsdokumentation, kein vollständiger Export der lokalen Konfiguration, kein produktiver Merge und kein Release. Private Entitätsnamen, Adressen, Gesundheitsdaten, Zugangsdaten und Rohprotokolle verbleiben lokal.

## Abschlussdiagnose – 09.12.2026, ca. 17:56 MEZ

- Sicherheitsabschaltung V2 nach erfolgreichem Core-Check neu geladen; abschließender Core-Check ebenfalls erfolgreich. Laufzeitprüfungen der 60/65/70-Minuten-Sequenz und Nachtfilter bleiben offen.
- 30 Automationen, 22 Sensorstatushelfer, 3773 registrierte Entitäten und 225 Geräte. Statische Prüfung von 16 Dateien einschließlich Dashboards: keine Treffer für die gezielt gesuchten Alt-Entitäten oder alte Controller-Adresse; keine fehlenden Gerätezuordnungen. 64 unregistrierte Referenzkandidaten (einschließlich Dienstnamen, dynamischer und YAML-basierter Entitäten), 24 alte Automationsregistry-Kandidaten, eine referenzierte deaktivierte Medienentität. Altes Bett-Versorgungsgerät ohne statische Treffer; keine automatische Löschung. Live-Status und semantische Zuordnung noch prüfen.
- Alle sechs WLED-Controller erreichbar, UDP-Synchronisierung deaktiviert. Alle sechs mit Einschaltung beim Start konfiguriert; fünf verwenden ein Startpreset, das Einschalten anfordert. Neustart kann unerwünschte Beleuchtung verursachen. Zeitgleiche Schaltvorgänge mehrerer Controller auch im Recorder sichtbar; Ursprung nicht abschließend belegt. Startparameter noch unverändert.
- Protokoll zeigt wiederkehrende Warnungen bei Amazon-Gerätekommunikation und zwei Anker-Solix-API-Timeouts. Keine pauschale Deaktivierung dieser Integrationen.
- Gastagent zum Prüfzeitpunkt erreichbar. Vollständiger lokaler Backup-Auftrag angenommen, Existenz und Wiederherstellbarkeit des fertigen Backups noch separat prüfen. Keine VM-/Core-Neustarts beim Abschlussdurchlauf.
- Keine produktive Veröffentlichung, kein Merge, keine Rohprotokolle, privaten Kennungen oder Zugangsdaten veröffentlicht.

## Aktueller Stand – 09.12.2026, 17:52 MEZ

Dieser Nachtrag aktualisiert die weiter unten historisch dokumentierten offenen Punkte. Es handelt sich weiterhin um einen Entwicklungsstand, nicht um eine Freigabe.

- 30 Automationen konfiguriert; 22 neue Sensorstatushelfer für zehn Bewegungs-/Präsenzmelder und zwölf Tür-/Fensterkontakte. Helfer und Sensorüberwachung geladen, alle 22 initialisiert.
- WLED-Entitätsmigration, Flurreparatur und Korrektur der Bett-Nachtabschaltung lokal gespeichert, Konfigurationsprüfungen erfolgreich, Automationen neu geladen. Nicht mehr vorhandene Bettsteckdose durch WLED-Lichtziel ersetzt; keine separate Stromabschaltung. Vollständige Funktionstests bleiben offen.
- Flur: ein auffälliger Matter-Melder vorübergehend aus der Lichtsteuerung und Sicherheitsabschaltung entfernt; aktueller Türkontakt eingebunden. Abschaltung nach 120,58 s im Recorder bestätigt. Nächtlicher Schlafzimmerfilter mit offener Tür: zwei Sekunden Prüfverzögerung, zeitliches Korrelationsfenster von sieben Sekunden. Aktiviert, aber reale Unterscheidung zwischen Bettbewegung und Betreten des Flurs noch nicht nachgewiesen; Fehlunterdrückung möglich.
- Sensorüberwachung: 60-s-Zyklus, Nichterreichbarkeit nach 10 min, Dauerbelegung je nach Raum 60/120/180 min; reiner Präsenzsensor im Arbeitszimmer ohne Dauerbelegungsgrenze. Pushover-Dauerbelegungswarnung empfangen; gespeicherte Fehlerphase bestätigt. Wohnzimmermelder nach Batteriewechsel wieder erreichbar, Status automatisch zurückgesetzt. Auffälliger Flurmelder bleibt unter Beobachtung. Entwarnungsversand, Neustartpersistenz und Wiederholungsunterdrückung noch nicht vollständig praktisch bestätigt.
- Sicherheitsabschaltung V2 für fünf Räume lokal gespeichert: mindestens 60 min Abwesenheit und 60 min Einschaltdauer der aktuell eingeschalteten Leuchten, zweiter Versuch nach 5 min, Meldung nach weiteren 5 min. Im Bad gemeinsame Freigabe für beide Leuchten. Präsenz-, PC- und Alarmvorrang erhalten; zusätzliche Live-Prüfung vor Aktionen. YAML-Roundtrip und Änderung genau einer Automation bestätigt; abschließender Core-Check, Aktivierung und Laufzeittest zum Dokumentationszeitpunkt noch offen.
- Zweimaliger Ausfall des Gastagenten bei langen Befehlen; Dienst jeweils ohne VM-/Core-Neustart wiederhergestellt. Direkter interner, schlüsselbasierter SSH-Alternativzugang getestet. Größere Skripte erfolgreich darüber übertragen. Ursache der Agent-Ausfälle und Persistenz des SSH-Zugangs über Neustart noch nicht verifiziert.
- Abschlussprüfung geplant: Core-Check, Aktivierung der V2, statische Referenzprüfung einschließlich Dashboards und Registry, lesende WLED-Diagnose, Protokollprüfung und vollständige lokale Sicherung. Keine automatische Löschung unklarer Registry-Einträge oder Änderung der WLED-Startparameter. Kein Nachweis der Ursache spontaner WLED-Einschaltungen. Keine Zugangsdaten, IP-Adressen oder lokalen Rohprotokolle veröffentlicht.

## Ziel und Vorgehen

Bestehende Automationen raumweise konsolidieren; überlappende Schaltbefehle vermeiden, überflüssige Automationen entfernen, vorhandene Funktion erhalten. Keine Kameras als Bewegungsmelder. Medizinische Warnungen unabhängig von allgemeinen Lichtautomationen erhalten. Lokale Konfigurationssicherungen vor Änderungen erstellen; YAML und Home Assistant Core-Konfiguration prüfen. Änderungen erst nach ausdrücklicher Freigabe produktiv veröffentlichen.

Stand 09.12.2026: 34 ursprüngliche, 29 aktuell konfigurierte Automationen; ein verbleibendes Home-Assistant-Skript statt drei sowie lokale Python-Skripte für WLED. Der Core-Neustart vom Vorabend und die Erreichbarkeit der Oberfläche wurden bestätigt. Die jüngste WLED-Migration wurde lokal gespeichert und mit erfolgreicher Core-Konfigurationsprüfung abgeschlossen; das Neuladen dieser Änderungen und praktische Funktionstests sind noch nicht bestätigt. Weitere Reparaturen offen.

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
Eine gemeinsame Überwachung für fünf Räume: Küche, WC, Bad (einschließlich Spiegel), Flur und Arbeitszimmer. Nach 60 min ohne Präsenz erster Abschaltversuch, nach weiteren 5 min zweiter Versuch, nach weiteren 5 min Pushover bei verbleibendem Fehler. Zyklische Prüfung alle 30 s, zusätzlich Zustandswechsel und Start; raumbezogene Phasenhelfer, Präsenz- und Alarmvorrang. Arbeitszimmer zusätzlich nur bei gültigem PC-Leistungswert unter 60 W freigegeben. Ein erfolgreicher Abschaltvorgang im WC ist im Recorder nachvollziehbar. Ein dauerhaft als belegt gemeldeter Flursensor blockiert sowohl normale Abschaltung als auch Watchdog; eine separate Diagnosemeldung fehlt. Sensorfehlerüberwachung und vollständige Funktionstests bleiben offen. Die Zeitwerte beziehen sich auf die bestätigte Abwesenheit und die jeweiligen Versuchsphasen, nicht auf eine garantierte maximale Leuchtdauer.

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

Bestehende Automations-ID und Dashboard-Helfer erhalten; 19 Schaltziele, drei Phasen sofort / nach 2 / nach 7 Minuten. Zeitfenster 21–05 Uhr, Scharfstellung durch mindestens einen PC >120 W für zehn Sekunden, Abschaltung nach beiden PCs <60 W für 30 Sekunden. Neustartschutz, Abbruch bei Alarm, ungültigen Leistungswerten, erneuter Leistung >=60 W oder Sperrmodus. Nach Abbruch neue Scharfstellung erforderlich. Keine PC-Steckdosenabschaltung. Raum muss mindestens 60 Sekunden frei sein; unbekannte Präsenz schützt ebenfalls. Geschützte Ziele überspringen, nicht als Schaltfehler melden; keine erzwungene spätere Abschaltung. Drei Schaltversuche, fünf Sekunden Kontrollzeit, Pushover bei verbleibenden Fehlern. Eigenständige Flur-, Küchen- und Arbeitszimmerbeleuchtung aus Abschaltliste entfernt, nicht registriertes Tablet-Ziel entfernt. Wandflagge zu Beginn nur bei freigegebenem Raumschutz einschalten. Badezimmer-Schutzmodus bleibt. Medizinische Warnsequenz unverändert, betroffene PC-Leuchten während laufender Warnung bei zentraler Abschaltung geschützt. Kaffee-Hold bei Nachtabschaltung nur wenn Maschine seit mindestens 330 Sekunden ausgeschaltet und Betriebszustand eindeutig; laufende Zubereitung schützen. Konfigurationsprüfung erfolgreich; Core-Neustart am Vorabend bestätigt; reale Sequenz und tatsächliche Schutzwirkung noch nicht vollständig getestet. Die Abschaltliste enthält weiterhin eine nicht erreichbare Steckdosenentität der Bettbeleuchtung; Korrektur offen.

## Skripte und Helfer – teilweise bereinigt

Zwei alte WLED-Skripte und deren nicht mehr referenzierter REST-Command entfernt. Allgemeines Benachrichtigungsskript und aktiver Kaffee-Shell-Command erhalten. Core-Konfigurationsprüfung nach Bereinigung erfolgreich. Lokale Dateisicherungen vorhanden. 24 Registry-Automationsentitäten ohne passende YAML-ID und ein nicht direkt referenzierter Helfer gefunden; bewusst nicht aus laufendem Speicher gelöscht. Sonnenuntergangs-Helfer weiter im Dashboard referenziert und erhalten.

## Nachtrag – Diagnose und Reparaturstand 09.12.2026

### Bestätigte lokale Änderungen

- Sicherheitsabschaltung von drei auf fünf Räume erweitert; separate Flur- und Arbeitszimmer-Phasenhelfer vorhanden. Insgesamt 29 YAML-Automationen.
- Verwaiste REST-Command-Konfiguration entfernt; lokale Sicherung und Core-Prüfung erfolgreich, Oberfläche nach Neustart erreichbar.
- Eigenständige Bettbeleuchtungsautomation und lokaler Python-Shell-Command vorhanden; WLED-Steuerung über direkte JSON-API. Zusammenspiel mit Nachtabschaltung und Alarmbeleuchtung sowie Segmentwiederherstellung noch praktisch prüfen.
- Sechs WLED-Controller nach vorübergehendem Ausfall wieder direkt erreichbar; zum Diagnosezeitpunkt ein Segment je Controller. Vier Haupt-Lichtentitäten nach Umbenennung in der Registry geändert, zwei unverändert. Eine Controller-Adresse hat sich geändert. UDP-Senden und -Empfangen bei allen sechs zum Abfragezeitpunkt deaktiviert. Die Ursache früherer unbeabsichtigter Einschaltungen ist damit nicht bewiesen.
- Vier Automationen lokal auf die neuen WLED-Hauptentitäten migriert: zentrale Nachtabschaltung, medizinische Warnbeleuchtung, manuelle PC-/Raumbeleuchtung und GroupAlarm-Alarmbeleuchtung. Nicht mehr vorhandene Regal-Segmentziele aus redundanten Schaltlisten entfernt. Backup erstellt; weiterhin 29 Automationen; YAML-Roundtrip und `ha core check` erfolgreich. Neuladen und Funktionstests nicht bestätigt.
- Direkte IP-Ziele der beiden lokalen WLED-Python-Skripte stimmen mit den ermittelten Controller-Adressen überein. In den zusätzlich geprüften YAML-/Python-/Shell-Dateien keine Treffer für die vier alten Hauptentitäten oder die alte Controller-Adresse. Das ist keine vollständige Prüfung aller Dashboard-, Registry-, dynamischen oder externen Referenzen und kein Nachweis fehlerfreier Skriptlogik.

### Diagnosebefunde und vorbereitete Reparaturen (noch nicht bestätigt)

- Flur: Ein Matter-Bewegungsmelder meldete über viele Stunden dauerhaft Belegung, der zweite lieferte reguläre Zustandswechsel. Beide Abschaltpfade erfordern freie Präsenz; deswegen blieb auch die Fehlerbenachrichtigung aus. Physischer Defekt nicht nachgewiesen. Zusätzlich verweist der Haustürtrigger auf eine nicht mehr gefundene Entität; der tatsächliche Türkontakt wurde identifiziert. Reparatur vorbereitet: auffälligen Sensor vorübergehend aus beiden Flurpfaden entfernen, richtigen Türkontakt einbinden, 120 s Nachlauf, Alarmvorrang und Watchdog-Intervalle erhalten. Letzte lokale Kontrolle vor dem Reparaturbefehl zeigte die alten Referenzen noch vorhanden; Ausführung und Core-Prüfung dieser Reparatur stehen aus.
- Nachtabschaltung: Eine Tasmota-Steckdosenentität der Bettbeleuchtung war bereits vor der nächtlichen Fehlermeldung nicht verfügbar und wird weiterhin in der Nachtabschaltung referenziert. WLED selbst war erreichbar. Physische Versorgungsfunktion und Ziel-/Schutzlogik prüfen, bevor die Steckdose aus den Abschaltzielen entfernt oder durch die WLED-Lichtentität ersetzt wird. Kein Beleg für eine manuelle Sprachbedienung als eigentliche Fehlerursache.
- Sensorüberwachung: separate, deduplizierte Hinweise für nicht verfügbare oder fehlende Entitäten, auffällig lange Belegung und Wiederherstellung vorgeschlagen. Richtwerte: 10 min Nichterreichbarkeit, 60 min Belegung als Verdachtsmeldung. Keine erzwungene Abschaltung allein aufgrund langer Belegung oder unbekannter Sensorzustände. Noch nicht implementiert.
- Weitere offene Punkte: ein nicht verfügbarer Wohnzimmer-Bewegungsmelder, vollständige Entitätsreferenzprüfung, Ursachenanalyse spontaner WLED-Einschaltungen (Startkonfiguration, direkte API-Aufrufe, Wiederherstellung), Prüfung der tatsächlichen Laufzeit-Traces. Recorder-Daten waren bei der ersten Diagnose Ersatz für nicht erreichbare Live-API; sie sind kein gleichwertiger Echtzeitnachweis.

## Offene Arbeiten

1. Vorbereitete Flurreparatur durchführen und bestätigen, Bett-Nachtabschaltziele prüfen, Sensorfehlerüberwachung ergänzen. Danach bei inaktiven Warn-/Alarmsequenzen Automationen neu laden und Laufzeitstatus einschließlich Startschutz prüfen.
2. Alte Registry-Entitäten über unterstützte Oberfläche prüfen und gegebenenfalls löschen; dynamische, externe und Dashboard-Referenzen berücksichtigen. Keine direkte Manipulation der laufenden Registry.
3. Konfliktprüfung einschließlich Geräte-/Raumzielen, dynamischen Zielen, medizinischer Warnung, Kaffee-WLED, Gruppensteuerung und manueller Bedienung. Insbesondere direkte PC-Abschaltautomation, alter Haustür-Auslöser, WLED-Wiederherstellung und Wechselwirkungen zwischen medizinischer Warnung und Alarmbeleuchtung prüfen.
4. Praktische Tests aller bearbeiteten Abläufe, keine echte Alarmierung als spontanen Test auslösen. Schwellenwerte anhand realer PC-Leistung bestätigen. Konfigurationsprüfung ersetzt keinen Funktionstest.
5. Neues lokales vollständiges Backup nach Abschluss; weiterhin kein produktiver Merge oder Release ohne Freigabe.

## Abgrenzung

Dies ist ein dokumentierter Zwischenstand aus der Entwicklungsarbeit, keine Kopie des tatsächlichen lokalen Dateisystems. Lokale YAML-Dateien, Python-Skripte, dynamische Szenen und Helferzustände sind hier nicht vollständig gesichert. Für eine Wiederherstellung sind die lokalen Home-Assistant-Sicherungen erforderlich. Kein Merge, kein Release und keine Änderung am produktiven Installer.
