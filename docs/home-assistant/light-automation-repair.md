# Home Assistant – Lichtautomation und manueller Vorrang

> **Aktueller Einstieg (15.12.2026):** Diese Datei ist die chronologische Reparaturhistorie; ältere Regeln wurden teilweise durch V2 abgelöst. Maßgeblich für den rekonstruierten aktuellen Sollzustand sind das [technische Handbuch](technical-handbook.md) und die [Inventur, Abhängigkeiten und Wiederherstellung](inventory-and-recovery.md). Vollständiger aktueller YAML-Export und offene physische Tests bleiben ausdrücklich ausstehend.

## Stand: 2026-12-11

Die erste Reparatur wurde auf der Zielinstanz installiert: Konfigurationsprüfung und Core-Neustart erfolgreich, 36 auf 37 Automationen. Physische Abnahme noch offen. Der nachfolgende Küchen-Nachtrag ist noch nicht auf der Zielinstanz bestätigt. Keine private Konfiguration, eindeutigen Entitäts-/Gerätekennungen, Domains, Zugangsdaten oder Betriebsprotokolle veröffentlichen. Siehe PRIVACY.md.

## Fehlerbild und Ursachen

- Bewegungslicht in mehreren Räumen enthielt nur Einschaltaktionen; reguläre Ausschaltaktionen fehlten.
- Ein Beleuchtungsziel war nicht verfügbar.
- Eine manuelle Sperre wurde durch Zeitablauf bzw. Türereignisse automatisch aufgehoben.
- PC-Nachlauf konnte Beleuchtung abschalten, die nicht von dieser Automation eingeschaltet wurde.
- Sicherheitsabschaltung und gestaffelte Nachtabschaltung waren deaktiviert.

## Reparaturkonzept

- Bestehende Automations-IDs und individuelle Helligkeitsprofile erhalten.
- Flur: 90 Sekunden, Küche: 90 Sekunden, Bad: 300 Sekunden bestätigte Abwesenheit und Mindestlaufzeit. Die Küchenzeit wurde auf ausdrücklichen Wunsch von 180 auf 90 Sekunden geändert; erneute Belegung unterbricht die Wartezeit. Ein zusätzlicher Zustandsauslöser bei 90 Sekunden durchgehender Abwesenheit ergänzt die periodische Prüfung. Die Freigabe der manuellen AUS-Sperre in der Küche verwendet ebenfalls 90 Sekunden. Der Nachtrag ist erst nach lokaler Installation und Funktionsprüfung als umgesetzt zu bewerten.
- Badezimmer: Bademodus und geschlossene Tür schützen. WC: vorhandene Tür-/Belegungslogik erhalten; explizite manuelle Sperre nicht automatisch zurücksetzen.
- Küchen-Ersatzziel nur bei nicht verfügbarem primärem Licht verwenden; tatsächliche Zielzuordnung vor Ort verifizieren.
- Automatisches Einschalten registriert die Run-Kontext-ID in einem vorhandenen raumbezogenen Texthelfer. Automatisches Ausschalten nur bei nachweislich zugehörigem Lichtzustand. Externe Zustandsänderungen einschließlich Helligkeit/Farbe und direkte benutzerbezogene Licht-Serviceaufrufe entziehen die automatische Zuständigkeit.
- Manuelles AUS sperrt automatisches Einschalten im laufenden Belegungszyklus; automatische Freigabe erst nach bestätigter Abwesenheit. Manuelles EIN und nicht eindeutig zuordenbare Zustände werden nicht automatisch ausgeschaltet. Ein explizit gesetzter WC-Sperrhelfer bleibt bis zur manuellen Freigabe aktiv.
- Grenzen: Integrationen und Sprachassistenten können Kontextinformationen verlieren; redundante Befehle ohne beobachtbare Änderung sind nicht immer erkennbar. Unklare Schaltursachen führen zu einem konservativen Verzicht auf automatische Abschaltung. Ein manueller Vorrang für sämtliche Geräte ist damit nicht vollständig garantiert.
- Sicherheitsabschaltung: bei bestätigter Abwesenheit und automatisch zugeordnetem Licht nach 60/65 Minuten zwei Versuche, nach 70 Minuten Benachrichtigung, falls weiterhin eingeschaltet und Zuständigkeit unverändert. Alarm- und PC-Schutz beachten. Nicht zuordenbare manuell geschaltete Beleuchtung wird absichtlich nicht abgeschaltet.
- Nachtabschaltung bleibt unverändert deaktiviert, bis alle Schaltziele sicher in die Zuständigkeitslogik aufgenommen sind. Andere Beleuchtungs-, Lüfter-, Heizungs- und Alarmabläufe nicht pauschal umschreiben. Einzelne bislang nicht zugeordnete Lichtziele (z. B. Spiegel und Bettbeleuchtung) sind nicht vollständig durch diese Änderung abgedeckt.

## Installation und Wiederherstellung

Lokaler Reparaturblock sichert die Automationsdatei mit Zeitstempel, prüft erwartete IDs und YAML-Rundlauf, schreibt atomar, führt den vollständigen Home-Assistant-Konfigurationscheck aus und stellt bei dessen Fehlschlag die gesicherte Datei wieder her. Erst nach erfolgreichem Check wird Core neu gestartet. Vorhandene Texthelfer müssen verfügbar sein. Keine Löschung alter Entitäten, keine Änderung von Zugangsdaten. Das lokal angepasste Skript wird wegen der privaten Konfiguration nicht in diesem öffentlichen Repository abgelegt.

## Prüfstand

- Bash-Syntax und Python-Kompilierung lokal erfolgreich.
- Testtransformation der 12 bereitgestellten Automationsdefinitionen: 7 angepasst, 1 hinzugefügt, übrige unverändert.
- YAML-Rundlauf erfolgreich; 334 Jinja-Templates syntaktisch geparst.
- Fünf isolierte Besitzprüfungen erfolgreich (passender Kontext, Benutzerkontext, abweichender Kontext, manueller Zustand, falsches Ziel).
- HA-Schema-/Konfigurationsprüfung erst bei Ausführung auf der Zielinstanz; kein erfolgreicher physischer Schaltvorgang oder Langzeitversuch behauptet.

## Abnahmetests (offen)

1. Bewegung bei ausgeschalteter Lampe: Licht einschalten und korrekte Helligkeit prüfen.
2. Raum verlassen: Ablaufzeit und tatsächliches Ausschalten prüfen.
3. Manuelles EIN, AUS, Dimmen und Farbwechsel per UI, Taster und Sprachassistent einzeln prüfen.
4. Türschutz/Bademodus sowie WC-Sperre prüfen.
5. Küchenziel bei verfügbarer und nicht verfügbarer Gruppe prüfen.
6. 60/65/70-Minuten-Ablauf inklusive Benachrichtigung bei nicht erfolgreicher Abschaltung prüfen.
7. PC-Nachlauf und Alarmvorrang prüfen; verbliebene Nachtabschaltungsziele separat integrieren.


## Gesamt-Reparaturkit – Nachtrag 2026-12-11

Status: lokal erstellt, **noch nicht auf der Zielinstanz installiert oder physisch abgenommen**. Die lokal zugeschnittene Implementierung enthält private Entitätszuordnungen und wird deshalb nicht veröffentlicht.

### Licht und Nachtbetrieb

- Flur und Küche: je 90 Sekunden zusammenhängende Abwesenheit; erneute Belegung unterbricht die Wartezeit. Expliziter State-Trigger bei 90 Sekunden ergänzt die periodische Prüfung.
- Bestehende Bad-, WC-, PC- und Sicherheitsabschaltungen werden erhalten; die Sicherheitsabschaltung bleibt aktiviert.
- Die bisher deaktivierte Nachtabschaltung wird mit der bestehenden PC-, Zeit-, Phasen- und Schutzlogik reaktiviert, jedoch werden die vorhandenen Schutzmakros zusätzlich auf eindeutig automatisch zugeordnete, verfügbare und unbelegte Schaltziele eingeschränkt. Nicht abgedeckte alte Dekorationsziele werden nicht ausgeschaltet. Eine vollständige Wiederherstellung sämtlicher historischer Nacht-Schaltziele ist damit ausdrücklich nicht gegeben.

### Heizkörper und einzelner Schlafzimmerlüfter

- Vier bestehende Heizkörper-/Fensterzuordnungen werden auf der Zielinstanz geprüft. Die bisherige zentrale Heizungsautomation wird durch vier raumbezogene Regeln ersetzt (bestehende zentrale ID für Schlafzimmer beibehalten, drei weitere IDs ergänzt).
- Fenster nach 5 Sekunden offen: Betriebsart und Sollwert persistent speichern, Heizbetrieb AUS. Nach 30 Sekunden stabil geschlossen: vorherige Einstellung wiederherstellen; Speicher erst bei passender Zustandsrückmeldung löschen. Bei unbekanntem Fensterzustand keine automatische Wiederaufnahme.
- Winterlicher Schlafzimmerzyklus ab Sonnenuntergang bis 08 Uhr: unter 19 °C Ziel 21 °C, ab 21 °C Zwischenziel 19 °C; höchstens 22 °C im Automatikbetrieb. Sommergrenze Mai–September 18 °C nur automatisch. Kein erzwungener Start eines bereits ausgeschalteten Thermostats. Andere winterliche Tado-Zeitpläne werden nicht durch feste Sollwerte ersetzt.
- Nur der ausdrücklich festgelegte Schlafzimmerlüfter wird neu gekoppelt. Tatsächlicher Heizbetrieb über HVAC-Aktion bzw. vorhandenen Ventilsensor: EIN; Heizpause: AUS. Fenster offen erzwingt AUS. Fenster geschlossen: manuellen Zustand oder Heizbedarf berücksichtigen. Manueller Modus/Geschwindigkeit werden beim Fensterzyklus soweit rückgemeldet wiederhergestellt.
- Je Heizkörper und Lüfter ein persistenter manueller Sperrhelfer (EIN = manuell, AUS = Automatik). Direkte zuordenbare Serviceaufrufe und beobachtete relevante externe Zustandsänderungen sperren die Automatik. Fensterschutz ist die ausdrücklich verlangte Ausnahme. Kurzzeitige Erwartungsprüfung (12 Sekunden) für verzögerte automatische Rückmeldungen. Unbeobachtbare redundante Befehle, Geräte ohne verlässlichen Kontext und gleichzeitige ununterscheidbare Bedienung sind nicht sicher erkennbar. Externe Zeitpläne können als manuell erkannt werden; explizite Sperrhelfer dienen der Freigabe.
- Bei abweichenden Entitäten oder nicht unterstützter Konfigurationsstruktur Abbruch vor Änderungen. Andere mögliche Referenzen werden gemeldet statt ungeprüft überschrieben. Andere Lüfter-, Alarm- und Gesundheitsautomationen bleiben unverändert.

### Bereitstellung und Test

- Installationsskript für den lokalen Virtualisierungshost: Backup betroffener YAML-Dateien, atomare Änderungen, voller HA-Konfigurationscheck, automatischer Rollback bei dessen Fehler, Core-Neustart nach erfolgreicher Prüfung. Separater manueller Rollback und rein lesender Testmodus.
- Beiliegendes Live-Diagnose-Template zeigt Geräte-/Sensorzustände, Sperrhelfer, Sollwerte, gespeicherte Fensterdaten und Automationsstatus. Bei nicht erreichbarer lokaler Live-API wird die Registry nur als Zuordnungsnachweis verwendet; sie ersetzt keine Live-Prüfung.
- Lokale Prüfungen erfolgreich: Bash-/Python-Syntax, YAML-Rundlauf, Testtransformation von 15 auf 18 repräsentative Automationsdefinitionen (übermittelte Lichtdefinitionen plus synthetische Heizungs-/Lüfter-Fixtures), 570 Jinja-Templates syntaktisch geparst, sechs Package-Konfigurationsvarianten inklusive Wiederholung.
- Simulierte Ablaufprüfungen erfolgreich: Schlafzimmer-Heizzyklus/Lüfter EIN, manuelle 24 °C und manuelles Lüfter AUS, Fenster AUS und Sollwertwiederherstellung, Rückkehr zur Automatik mit 22-°C-Grenze, unbekannter Fensterstatus, gespeicherter manueller Lüfterzustand, drei weitere Heizkörper ohne Lüftersteuerung, Flur/Küche 89/90-Sekunden-Grenze und Reset, Unterscheidung erwarteter Rückmeldung und externer Sollwertänderung.
- Die Simulation verwendet einen isolierten Action-Runner, nicht eine echte HA-Instanz. Physische Schaltvorgänge, Integrationsverhalten, Wiederanlauf nach realem Neustart sowie Langzeittests bleiben offen. Keine realen Sensorzustände für Tests fälschen.


### Live-Installation und Korrektur der Helferinitialisierung

Die Zielinstanz meldete erfolgreiche Konfigurationsprüfung und Core-Neustart (37 auf 40 Automationen). Die Registry enthält die erwarteten Entitäten; der lokale Live-API-Zugriff war nicht verfügbar. Im anschließend manuell ausgeführten Live-Template zeigte sich: neu angelegte persistente Texthelfer stehen bei Erstinitialisierung auf `unknown`. Die Verfügbarkeitsbedingung der Heizungs- und Lüfterabläufe verhindert deshalb die Ausführung des Fensterschutzes. Korrektur: Vor dieser Bedingung pro Ablauf ausschließlich vorhandene Texthelfer im Zustand `unknown` auf `idle` setzen; gespeicherte Fensterdaten und manuelle Sperren unverändert lassen. Keine YAML-Initialwerte erzwingen, da diese gespeicherte Zustände beim Neustart überschreiben könnten. Der Korrekturblock ist noch nicht auf der Zielinstanz bestätigt. Das Hauptlicht eines Raums ist weiterhin nicht verfügbar; das alternative Schaltziel ist nur ein Provisorium. Ein kombinierter Temperatursensor ist unbekannt, die Heizungslogik verwendet in diesem Fall die verfügbaren Einzelmessungen. Lichtzustände ohne automatisch nachweisbare Zuordnung sind absichtlich vor Abschaltung geschützt. Physische Abnahme und Langzeittest stehen aus.

### Live-Prüfung nach Helferinitialisierung

Alle fünf Fensterspeicher liefern gültige Zustände. Drei Heizkörper mit geschlossenen Fenstern befinden sich im Automatikbetrieb, ihre Speicher sind leer (`idle`). Im Raum mit offenem Fenster meldet das Thermostat `off`, und der ursprüngliche HVAC-Modus und Sollwert sind persistent gespeichert. Der gekoppelte Lüfter meldet ebenfalls `off`, sein vorheriger Zustand samt Geschwindigkeits- und Modusinformation ist gespeichert. Da er bereits zuvor ausgeschaltet war, ist die Abschaltung eines laufenden Lüfters dadurch noch nicht bewiesen. Wiederherstellung beim Schließen, tatsächlicher Heizbedarf, manueller Vorrang, redundante Bedienbefehle und physische Licht-/Langzeittests bleiben offen. Keine privaten Live-Werte oder Gerätekennungen übernommen.

### Änderung der manuellen AUS-Freigabe

Auf ausdrücklichen Nutzerwunsch darf eine neue reguläre Einschaltanforderung nach manuellem AUS sofort wieder automatisch einschalten, ohne zunächst eine vollständige Abwesenheitsfrist abzuwarten. Die bisherigen Einschaltwächter aller fünf verwalteten Räume und des PC-Orientierungslichts werden gezielt angepasst: `manual:off` und der uneindeutige Toggle-Marker `manual:hold` blockieren die nächste gültige Einschaltanforderung bei tatsächlich ausgeschaltetem Ziel nicht mehr. Die bestehende Ereignislogik, Zeitstempelprüfung, Lampenzustandsprüfung, manuelles EIN, Besitzprüfung vor automatischem AUS, explizite WC-Sperre, Bademodus, Alarm- und PC-Schutz bleiben erhalten. Keine periodische neue Einschaltaktion eingeführt; bereits anstehende Belegung allein erzeugt keine neue Bewegungsflanke. Die Änderung ist als lokaler Patch bereitgestellt, Installation und physische Prüfung stehen aus. Die Küchenzielauswahl bleibt auf Hauptlicht und Ausweich-Unterbauleuchte beschränkt; eine direkte Einschaltung der getrennten Schrankrelais durch die Bewegungsautomation ist im Live-YAML nicht vorhanden, die externe Schaltursache bleibt offen.

### Physische Abnahme: Flur

Die Installation des Freigabe-Patches für alle sechs betroffenen Automationen wurde mit erfolgreichem HA-Konfigurationscheck und Core-Neustart bestätigt. Anschließend bestätigte der Betreiber alle sechs realen Flurtests: automatisches Einschalten bei Betreten, manuelles Ausschalten, Freimeldung des Bewegungsmelders, automatisches Wiedereinschalten beim erneuten Betreten, Ausschalten nach 90 Sekunden Abwesenheit und erneutes automatisches Einschalten. Der normale Flur-Schaltzyklus einschließlich manuellem AUS ist damit praktisch abgenommen. Manuelles EIN, Dimmen/Farbe, Alarmvorrang und Langzeitschutz wurden mit diesem Test nicht gesondert geprüft. Weitere Räume bleiben in der Abnahme offen. Keine weitere Änderung an der Flurkonfiguration erforderlich.

### Physische Abnahme: Küche

Alle acht vom Betreiber durchgeführten Tests bestanden: automatisches Einschalten der erreichbaren Deckenbeleuchtung, Unterbauleuchten und beide getrennten Schrankrelais bleiben aus, manuelles Ausschalten, erneute automatische Einschaltung beim Betreten, Abschaltung nach 90 Sekunden durchgehender Abwesenheit und Unterbrechung der Abschaltzeit durch erneute Bewegung. Der normale Küchen-Schaltzyklus ist damit praktisch abgenommen; keine weitere Konfigurationsänderung erforderlich. Ausweichbeleuchtung bei tatsächlicher Nichterreichbarkeit des Hauptlichts, manuelles EIN/Dimmen und Langzeitschutz wurden nicht separat getestet. Die Ursache historischer unzugeordneter Relaisschaltungen bleibt ungeklärt, im aktuellen Test trat der Fehler nicht auf. Keine privaten Gerätekennungen oder Betriebsdaten übernommen.

### Erweiterung der Sicherheitsabschaltung: Esszimmer

Lokaler Patch ergänzt die fünf bestehenden Überwachungszweige um zwei unabhängige dekorative Lichtziele (Regal und Schrank). Beide erhalten eigene persistente Besitz-/Phasenhelfer, einen gemeinsamen Anwesenheitsschutz und die vorhandene 60-/65-/70-Minuten-Logik samt Alarmvorrang. Keine neue Einschaltaktion. Bestehende direkt adressierte automatische Einschaltaktionen der Kaffeemaschinen- und PC-Orientierungsautomation erhalten Besitzmarkierungen ausschließlich bei zuvor ausgeschaltetem Ziel. Andere Automationen und dynamische Zielauflösungen werden nicht pauschal umgeschrieben; weitere direkte Referenzen und Anzahl erkannter Einschaltquellen werden ausgegeben. Manuell eingeschaltete oder nicht eindeutig zuordenbare Beleuchtung bleibt geschützt. Ein absolutes Zeitlimit für manuell eingeschaltete Lichter ist ausdrücklich nicht implementiert. Lokale Fixture-Tests: YAML-Rundlauf, Jinja-Syntax, sieben getrennte Überwachungszweige, unveränderte fünf bisherige Zweige, korrekte Instrumentierung statischer Einschaltaktionen und unveränderte manuelle Fremdautomation erfolgreich. Backup beider betroffener Konfigurationsdateien, HA-Konfigurationsprüfung und Rollback beim Fehlschlag integriert. Installation, tatsächliche Kontextweitergabe der Geräteintegration und physische Langzeitprüfung stehen offen. Keine privaten Gerätekennungen veröffentlicht.

### Korrektur der Lichtwächter nach erneutem Live-Fehler

Recorder-Verlauf bestätigt mehrere reguläre 90-Sekunden-Abschaltungen, aber auch einen Konflikt im gemeinsamen Küchenwächter: Zustandswechsel der zweiten Leuchte überschrieben die automatische Zuordnung der Hauptleuchte, wodurch deren Abschaltung ausblieb. Erfolgreiche automatische AUS-Rückmeldungen wurden teilweise kurz als manuelles AUS klassifiziert. Der lokale Korrekturpatch für sieben Wächter wurde laut Installationsausgabe mit erfolgreicher Konfigurationsprüfung, Backup und Core-Neustart installiert. Abschaltzeiten sowie Heizungs- und Lüftersteuerung unverändert. Erneute physische Abnahme, gleichzeitige Rückmeldungen mehrerer Lichtziele und Langzeitschutz noch offen. Ursache unzugeordneter zusätzlicher Einschaltvorgänge nicht nachgewiesen. Keine privaten Kontextkennungen oder Betriebsprotokolle veröffentlicht.

### 2026-12-13: Unabhängiges Licht-Zeitlimit und Ursachenprotokoll

Erneute Live-Beobachtung: Dekorationsbeleuchtungen bleiben mehrere Stunden aktiv; mehrere WLED-Zustandswechsel erfolgen zeitgleich ohne dokumentierte HA-Ursache. WLED-UDP-Synchronisierung ist ein konkreter, noch unbestätigter Verdacht. Isolationsversuch: Sync-Senden und -Empfangen über die vorhandenen WLED-Schalter vorübergehend deaktivieren, Zustand anschließend überprüfen. Eine dauerhafte Änderung der WLED-Gerätekonfiguration wird nicht ungeprüft vorgenommen.

Lokaler Patch ersetzt ausschließlich die bisherige Sicherheitsabschaltung und ergänzt eine Diagnoseautomation sowie unabhängige persistente Zeit-/Phasenhelfer für elf konkrete Lichtziele. Sicherheitsabschaltung als ausdrückliche Ausnahme vom normalen manuellen Vorrang: 60 Minuten ununterbrochen EIN, bei erfüllten Raumschutzbedingungen erster Abschaltversuch; zweiter frühestens fünf Minuten später und frühestens bei 65 Minuten; Meldung frühestens weitere fünf Minuten später und bei mindestens 70 Minuten. Kein Einschaltbefehl. Kein Kontextnachweis als Abschaltvoraussetzung. Alarm-, Präsenz-, Tür-, Bademodus-, expliziter WC-Schutz und PC-Schutz bleiben erhalten. Für zwei PC-nahe Dekorationsleuchten mangels bestätigtem Präsenzsensor nur PC-Leistung als Schutzkriterium; Kaffee-Dekorationslicht zusätzlich bei laufendem bzw. unklarem Gerätebetrieb geschützt. Neue Zeitmessung kann beim erstmaligen Start mit bereits eingeschalteter Beleuchtung erst ab beobachtetem Zustand beginnen. Zustände während eines HA-Ausfalls sind nicht sicher rekonstruierbar. Diagnose protokolliert ausgewählte Serviceaufrufe und Schaltzustände mit lokalen Kontextreferenzen; externe Netzwerkbefehle sind damit nicht direkt nachweisbar. Keine privaten Daten veröffentlicht. Lokale Bash/Python/Jinja/YAML-Prüfung sowie Fixture mit elf Zweigen und Abbruch bei erneuter Installation erfolgreich. Reale Installation, WLED-Isolation und Langzeittest stehen offen.

### 2026-12-13: Vorbereitung der nächsten Abnahme

Neue Betreiberbeobachtungen: Flurbeleuchtung nachts zu hell; Schlafzimmer unter 19 °C ohne selbstständige Heizanforderung. Prüfung der bisherigen lokalen Skriptquellen bestätigt zwei konkrete Implementierungsprobleme: sowohl Bewegungslicht als auch PC-Orientierung forderten nachts 100 % bei 2700 K; eine explizite OFF-Bedingung verhinderte den automatischen Heizwiederanlauf. Die tatsächliche aktuelle Installation und mögliche weitere Sperren müssen vor dem Patch überprüft werden.

Vorbereitet ist ein lokales Prüf-/Reparaturpaket mit standardmäßig ausschließlich lesendem Audit, Recorder-Verläufen, ausgewählten Kontextreferenzen, gespeicherten Trace-Metadaten soweit verfügbar, Automations-/Szenen-/Skriptreferenzen, WLED-Sync-Entitäten, Live-Template und Abnahmeanleitung. Keine Zugangsdaten oder privaten Entitätszuordnungen veröffentlicht. Die gezielte Vorschau prüft die erwartete Struktur; Anwendung erfordert die SHA256 der Vorschau, erstellt ein Backup und enthält Rücksicherung bei fehlgeschlagenem HA-Konfigurationscheck. Keine anderen Automationen pauschal überschreiben.

Korrekturkandidat: beide Flurprofile abends 2 % RGB-Weiß (bei reinem Farbtemperaturgerät kältestes unterstütztes Weiß; unbekannte Fähigkeit führt zu keinem hellen Fallback). Tagesprofil unverändert. Schlafzimmer-Wiederanlauf nur bei freigegebenem manuellen Helfer, seit mindestens 30 Sekunden geschlossenem Fenster, leerem Fensterspeicher, Winter-Nachtbetrieb, gültiger Temperatur unter 19 °C und unterstütztem Heizmodus; Ziel 21 °C. Keine manuelle Sperre automatisch zurücksetzen. Bestehende Fenster- und Lüfterlogik bleibt unverändert. Externe Befehle mit verlorenem Kontext und Tado-Zeitplan bleiben offene Diagnosepunkte.

Lokale Prüfungen: Bash/Python-Syntax, YAML-Rundlauf, Jinja-Parsing, zehn isolierte Wiederanlauf-Bedingungen, zwei Lichtprofile, unveränderte sonstige Automationen, wiederholbare Transformation, Abbruch bei fehlender ID. Backup-/Rollback-Code vorhanden, nicht auf echter Zielinstanz ausgeführt. Installation, Ursachen der WLED-Einschaltungen, tatsächliches Stundenlimit, kombinierter Temperatursensor und physische Gesamt-Abnahme offen. Keine Veröffentlichung des privaten Reparaturskripts und kein Release.

### 2026-12-13: Audit und kombinierter Reparaturkandidat V2

Das lokale Audit bestätigt: 40 Automationen, neue unabhängige Stundenabschaltung und Ursachenprotokoll noch nicht installiert. Normale Bewegungsabschaltung eines Raums nach 90 Sekunden nachgewiesen. Ein Flurprofil enthielt weiterhin 100 % Warmweiß, das andere hatte keinen expliziten Dimmwert. Persistenter Heizungs-Fensterspeicher wartet auf AUTO, obwohl der feste Sollwert mit HEAT zurückgemeldet wird; ein kontextloser Übergang in AUTO hatte die manuelle Sperre aktiviert. Heizungsabhängiger Lüfterbetrieb im Verlauf bestätigt. Mehrere WLED-Leuchten und Segmententitäten zeigen zeitgleiche Zustands-/Verfügbarkeitswechsel; zwei Sender aktiv, alle erfassten Empfänger aus. Ursache nicht bewiesen.

Kombinierter lokaler Patch: beide Flurprofile abends 2 % RGB-Weiß bzw. kältestes unterstütztes Weiß; tags vorhandenes Profil, 25 % falls kein Dimmwert. Bedingter Nacht-Wiederanlauf aus OFF nur bei freigegebenem manuellen Modus und geschlossenem Fenster. Tado-Fensterwiederherstellung akzeptiert bei fester Sollwertanforderung HEAT statt AUTO, ohne eine nicht erfüllbare AUTO-Bestätigung zu verlangen. Bei bereits passendem AUTO-Zustand bleibt dieser erhalten. Kontextlose Übergänge in/innerhalb AUTO werden nicht automatisch als manuell klassifiziert; explizite Benutzerbefehle und bereits gesetzte Sperren bleiben erhalten. Passende verzögerte Tado-Rückmeldungen bis 60 Sekunden berücksichtigen. Externe manuelle Bedienung ohne Kontext kann weiterhin nicht immer sicher unterschieden werden. Elf unabhängige Lichtlimits und Ursachenprotokoll werden gemeinsam installiert. WLED-Direktdiagnose liest ausschließlich lokale Geräteinformationen/Sync-Zustände und meldet übereinstimmende Zuordnungen; keine privaten Kennungen veröffentlicht und keine Geräteparameter automatisch geändert. Bestehende Schutzbedingungen bleiben erhalten. Vorschau, SHA256-Prüfung, Sicherung und Rollback bei Konfigurationscheck-Fehler. Lokale Transformationstests an vier Heizungs-Fixtures, beiden Flurprofilen, elf Zeitlimit-Zweigen, YAML-Rundlauf und wiederholbarer Transformation bestanden. Reale Installation, Live-Abnahme und WLED-Ursachenanalyse offen. Der alte kombinierte Temperatursensor bleibt separat zu korrigieren; gültige Einzelwerte dienen weiterhin als Fallback. Kein Release.

### Installation V2 bestätigt

Betreiber meldet erfolgreichen Konfigurationscheck, Backup, 40 auf 41 Automationen und bestätigten Core-Neustart. Vier Heizungsregeln, zwei Flurprofile, elf unabhängige Lichtlimits und Diagnoseautomation installiert. Direkte WLED-Abfrage: sechs erreichbare, unterschiedlich adressierte Controller, keine ausgegebene doppelte Zuordnung; alle Empfänger aus, zwei Sender an, keine aktiven Presets/Playlists gemeldet. Ein Controller hat nur rund 16 Minuten Laufzeit, ein unbeabsichtigter Neustart ist möglich, aber nicht bewiesen. Ursache der Einschaltungen weiterhin offen; Sync-Isolation, Laufzeitvergleich und Live-Funktionsprüfung erforderlich. Kein Nachweis der realen 60/65/70-Minuten-Abschaltung. Bettlicht wird im Ursachenprotokoll erfasst, ist jedoch nicht eines der elf unabhängigen Zeitlimit-Ziele. Keine privaten Geräteadressen oder Kennungen übernommen.

### 2026-12-13: Erneute physische Abnahme Flur-Nachtbetrieb

Der Betreiber bestätigt alle sechs praktischen Prüfungen nach Installation V2: manuelles Ausschalten, Freimeldung des Bewegungsmelders, automatisches Wiedereinschalten bei erneuter Belegung, maximal 2 % Helligkeit, RGB-Reinweiß und Abschaltung nach 90 Sekunden Abwesenheit. Flur-Nachtbetrieb im normalen Bewegungszyklus bestanden. PC-Orientierung als eigenständiger Auslöser, Langzeitschutz und Alarmvorrang nicht separat geprüft. Live-Ausgabe bestätigt zusätzlich leeren Schlafzimmer-Fensterspeicher, freigegebenen manuellen Heizungshelfer, ausgeschalteten Lüfter bei Heizpause, initialisierte elf Lichtlimit-Helfer, aktives Ursachenprotokoll sowie alle zwölf WLED-Sync-Schalter aus. Verdächtige zeitgleiche WLED-Schaltungen im übermittelten Protokoll lagen vor Deaktivierung der letzten Sender; ursächlicher Zusammenhang nicht nachgewiesen. Keine privaten Betriebswerte veröffentlicht. Keine weitere Konfigurationsänderung für den bestandenen Flurtest.

### 2026-12-15: Konsolidierte technische Dokumentation

Ergänzt wurden das technische Handbuch (Prioritäten, Raumlogik, exakte V2-Schutzbedingungen, Helferformate, Tado-/WLED-Verhalten, Dashboard, Ablaufdiagramme und Abnahmematrix) sowie ein quellenbezogener Automationskatalog mit Konfliktmatrix, privatem Inventur-Export, Wiederherstellungsverfahren und verbindlichem Dokumentationsstandard. Grundlage sind die zuletzt vorliegenden Konfigurationsauszüge und Installationsskripte; eine vollständige aktuelle Definition aller 41 Automationen ist weiterhin nicht verfügbar. Fehlende Details sind einzeln gekennzeichnet. Keine privaten Daten, kein Merge und kein Release.
