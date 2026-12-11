# Home Assistant – Lichtautomation und manueller Vorrang

## Stand: 2026-12-11

Lokaler Reparaturentwurf, noch nicht in einer realen Home-Assistant-Instanz funktionsgeprüft. Keine private Konfiguration, eindeutigen Entitäts-/Gerätekennungen, Domains, Zugangsdaten oder Betriebsprotokolle veröffentlichen. Siehe PRIVACY.md.

## Fehlerbild und Ursachen

- Bewegungslicht in mehreren Räumen enthielt nur Einschaltaktionen; reguläre Ausschaltaktionen fehlten.
- Ein Beleuchtungsziel war nicht verfügbar.
- Eine manuelle Sperre wurde durch Zeitablauf bzw. Türereignisse automatisch aufgehoben.
- PC-Nachlauf konnte Beleuchtung abschalten, die nicht von dieser Automation eingeschaltet wurde.
- Sicherheitsabschaltung und gestaffelte Nachtabschaltung waren deaktiviert.

## Reparaturkonzept

- Bestehende Automations-IDs und individuelle Helligkeitsprofile erhalten.
- Flur: 90 Sekunden, Küche: 180 Sekunden, Bad: 300 Sekunden bestätigte Abwesenheit und Mindestlaufzeit. Diese Zeiten sind vorläufige Implementierungsentscheidungen.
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
