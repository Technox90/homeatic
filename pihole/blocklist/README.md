# Pi-hole Blocklist

Hier werden eigene Domains bzw. eigene zusätzliche Blockeinträge gepflegt.

Die eigenen Einträge können in `blocklist.txt` abgelegt werden.

Format: eine Domain pro Zeile.

## Werbung und Tracking

Google Ads/AdSense, DoubleClick, Outbrain und Taboola sowie der mutmaßliche Marketing-Endpunkt tagm.tchibo.de. Exakte Domains, keine URL-Pfade oder Regex. Übergeordnete Domains sind keine Garantie für Subdomain-Sperren. Werbelinks und Shop-Funktionen können beeinträchtigt werden. Tchibo-Endpunkt funktional noch nicht verifiziert.

Nach Synchronisierung DNS-Abfragen gegen Pi-hole testen. Bei Problemen den betreffenden Eintrag entfernen oder gezielt freigeben und erneut synchronisieren.
