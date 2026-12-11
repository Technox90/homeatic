# Datenschutz und Veröffentlichung

Diese Regeln gelten für alle öffentlich bereitgestellten Projektinhalte, einschließlich Quellcode, Dokumentation, Tests, Konfigurationsbeispielen, Logs, Screenshots, Issues, Pull Requests und Releases.

- Einzige zulässige persönliche Kennzeichnung des Projektbetreibers: `Technox90`.
- Keine persönlichen Namen, Adressen, Ortsnamen, persönlichen Organisationsbezüge, privaten E-Mail-Adressen oder privaten Domains. Neutrale Beispiele wie `example.com` und allgemeine Bezeichnungen verwenden.
- Eigene öffentliche IPv4-Adressen (Heimanschluss, Router und externe Server) in Text und Screenshots vollständig durch `x.x.x.x` ersetzen, eigene öffentliche IPv6-Adressen durch `xxxx:xxxx:xxxx:xxxx::xxxx`.
- Private IPv4-Adressen gemäß RFC 1918, Ports, VM-/CT-IDs, technische Gerätenamen und allgemein bekannte öffentliche DNS-Adressen dürfen erhalten bleiben.
- Keine eindeutigen privaten Gerätekennungen, MAC-Adressen, Seriennummern, personenbezogenen Protokolle oder Zugangsdaten veröffentlichen. Secrets ausschließlich lokal oder über geeignete Secret-Verwaltung beziehen.
- In ausführbaren Skripten keine ungültigen Maskierungswerte als echte Zieladressen einsetzen: stattdessen Einstellungen, Umgebungsvariablen oder explizite Benutzereingaben verwenden.
- Technische Dokumentation vollständig erhalten. Änderungen, Abhängigkeiten, Tests, Fehlerbehebungen und offene Punkte nachvollziehbar dokumentieren. Nicht ausgeführte Tests nicht als bestanden ausgeben.
- Vor Veröffentlichung auch Dateinamen, Commit-Metadaten, eingebettete Inhalte und Anhänge kontrollieren. Bestehende Git-Historie, Tags und Releases sind gesondert zu prüfen; ein normaler Commit entfernt Altinhalte nicht aus früheren Versionen.
- Bei versehentlich veröffentlichten Zugangsdaten diese widerrufen oder rotieren. Historienbereinigung nur koordiniert durchführen.
