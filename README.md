# Homeatic / Homelab

Repository für Home Assistant, Proxmox VE, Pi-hole und die zugehörigen Homelab-Werkzeuge.

## Aktueller Stand

**Aktueller Stand: V199 · Proxmox Master Installer · 29.12.2026**

➡️ **[Aktuelle Proxmox-Dokumentation](proxmox/README.md)**  
➡️ **[Vollständige Versionshistorie](proxmox/HISTORY.md)**

Bestehende Installationen: [einmalige Layout-Migration V164](proxmox/README.md#v164--einmalige-migration-bestehender-installationen).

## Bereiche

| Pfad | Inhalt |
|---|---|
| `proxmox/` | Master-Installer, Module, Tools, Dokumentation und History |
| `proxmox/src/` | **Quellen** des Installers und des Dashboard-Moduls ([Aufbau](proxmox/src/README.md)); `proxmox.sh` und `modules/dashboard.sh` werden daraus erzeugt |
| `dashboard/` | Dashboard-Basisquellen, Styles, JavaScript und neutrale Branding-Platzhalter |
| `pihole/` | DNS-Einträge, Allow-/Blocklisten und Pi-hole-Daten |

## Installationsempfehlung (Host-RAM)

| Konfiguration | Empfohlener Mindest-RAM |
|---|---:|
| Proxmox mit Linux-Diensten und Home Assistant, ohne Windows-VM | 32 GB |
| Zusätzlich mit Windows-VM | 42 GB |
| Weitere VMs oder intensive KI-Nutzung | 64 GB oder mehr empfohlen |

Die Werte sind Planungsempfehlungen, keine Installationssperren oder Garantie bei gleichzeitiger Spitzenlast. LXC-RAM-Limits sind keine vollständigen physischen Reservierungen. VM-RAM, Host-Reserve, zusätzliche Dienste und gleichzeitig geladene Ollama-Modelle berücksichtigen. Alle Gastwerte sind anpassbar.

## Proxmox Schnellinstallation

Auf dem Proxmox-Host als `root`:

```bash
curl -fsSL https://link.2mycloud.de/proxmox -o /root/proxmox.sh && chmod +x /root/proxmox.sh && /root/proxmox.sh
```

Direkte RAW-Quelle:

```text
https://raw.githubusercontent.com/Technox90/homeatic/refs/heads/main/proxmox/proxmox.sh
```

Der Installer besitzt seit V147 ein Self-Update. Seit V184 prüft er beim Start das neueste geprüfte GitHub-Release und installiert nur neuere Versionen (kein Downgrade). Releases entstehen automatisch, sobald die CI auf `main` erfolgreich war.

## Wichtige Installer-Funktionen

Der Installer kann unter anderem verwalten:

- Home Assistant OS
- Paperless-ngx + PostgreSQL + Redis + Ollama
- Pi-hole + Unbound + Pi-hole Exporter
- NetAlertX
- Uptime Kuma
- Vaultwarden
- Stirling PDF
- Speedtest Tracker
- Scrutiny
- PVE-UPS
- Prometheus / PVE Exporter / Grafana
- EMQX
- weitere optionale Dienste
- lokale Proxmox-CA und TLS
- externe URLs per nginx + Let's Encrypt
- Dashboard mit Menü, Kategorien, USV, Pi-hole, Layouts und mehreren Ansichten
- automatische Updates, Diagnose und Healthchecks

## Dashboard

Das Dashboard liegt lokal unter:

```text
/opt/dashboard/
```

Eigene Branding-Dateien:

```text
/opt/dashboard/static/assets/logo.png
/opt/dashboard/static/assets/favicon.png
```

**Update-Regel:** Ein normales Dashboard-Update verändert diese beiden Dateien niemals. Seit V152 bleiben außerdem die bereits aktuellen Dashboard-Programmdateien erhalten; der Installer setzt sie nicht mehr auf die V139-Basis zurück.

Bei Erst-/Neuinstallation werden nur dann neutrale, vollständig transparente PNG-Platzhalter aus dem Repository angelegt, wenn die jeweilige Datei noch fehlt.

Repository-Platzhalter:

```text
dashboard/assets/logo.png
dashboard/assets/favicon.png
```

Das Dashboard verwendet bei leerem/transparentem `logo.png` automatisch den konfigurierten Text-Fallback.

Dashboard aktualisieren:

```text
Hauptmenü → 1 Basis-Systeme → 2 Server-Dashboard installieren / aktualisieren
```

## Dateilayout

```text
/root/passwort/          aktive Secrets
/home/passwort/          lokale Secret-Sicherung
/home/downloads/         Downloads / wiederverwendbare Artefakte
/home/backups/           Backups
/home/diagnose/          Diagnoseberichte und Logs
/home/img/               Images / Container-/Template-Caches
/opt/dashboard/         installierter Dashboard-Code
```

## Passwortmanager

- [Vaultwarden / Bitwarden – Android, iOS und PC](proxmox/passwortmanager/README.md)
- [Optionales verschlüsseltes Vaultwarden-Offsite-Backup](proxmox/VAULTWARDEN-BACKUP.md)

## Pi-hole

Standardmäßig werden unter anderem folgende Listen eingebunden:

**Block**
- HaGeZi Pro
- HaGeZi TIF

**Allow**
- Homeatic-Allowlist aus diesem Repository
- HaGeZi Referral Native

Lokale DNS-/CNAME-Dateien liegen unter `pihole/`.

## Dokumentationsregel

Bei jeder neuen Installer-Version werden künftig gemeinsam aktualisiert:

1. `README.md`, `proxmox/VERSION` und die Quellen unter `proxmox/src/` (danach `python3 proxmox/build.py`)
2. `proxmox/README.md`
3. `proxmox/HISTORY.md`
4. `proxmox/CHATGPT-HANDOFF.md`
5. CI-Prüfungen unter `.github/workflows/`

> Reset-/Neuaufbau-Funktionen können VMs/LXC oder Dashboard-Daten entfernen. Vor destruktiven Aktionen Backups prüfen.

## Versionsverlauf – letzte 5 Versionen

### V199 · RAM-Standards und Installationsempfehlung

- Neue RAM-Standards: Home Assistant 8 GB (fest), Paperless/Ollama 16 GB, Pi-hole 1 GB, Uptime Kuma 2 GB, Stirling PDF 4 GB, Vaultwarden 1 GB, KitchenOwl 2 GB, PVE-UPS 512 MiB; Windows weiterhin 8 GB. Speedtest Tracker und Scrutiny bleiben optional verfügbar.
- 32 GB ohne Windows, 42 GB mit Windows. Bestehende Gäste und gespeicherte Profilwerte werden nicht automatisch verändert; keine Löschung und kein Neustart durch diese Versionsänderung. Die 512-MiB-Untergrenze gilt ausschließlich für PVE-UPS; andere Gäste behalten ihre bisherigen Mindestwerte, KitchenOwl nun mindestens 2 GB. Die Empfehlungen beruhen auf einer erfolgreichen RAM-Anpassung im laufenden Betrieb; Spitzenlast und frische Komplettinstallation sind nicht geprüft.

### V198 · Windows-IPv6 und Paperless-GPU-Zeitzonenabgleich

- Windows-VMs werden von der Linux-spezifischen IPv6-Synchronisierung ausgenommen. Paperless mit Ollama-GPU-Override wird bei korrekten Zeitzonen ohne unnötige Warnung geprüft; echte Konfigurationsfehler bleiben sichtbar.

### V197 · CPU-Last und I/O-Wartezeit

- CPU-Kachel und Browser-Tab zeigen CPU + I/O-Wartezeit bei gemeinsamem Messintervall, mit blau/violett geteiltem Balken. Aktive CPU und I/O bleiben getrennt messbar; CPU-Warnung basiert weiterhin auf aktiver CPU.

### V196 · Leistungskachel mit GPU-Modell

- Gemessene Leistung mit automatischer Benennung der NVIDIA-GPU und erkannter Intel-CPU-Grafik. Der lange Teilmessungshinweis ist nur noch per Tooltip verfügbar. Bestehende Berechnung und echte Gesamtmessung bleiben unverändert.

### V195 · Uhrzeitkorrektur und Live-Messdaten

- Zukunftsdatierte Messwerte werden verlustfrei archiviert, Live-API und Zeitreihen filtern nach Serverzeit. CPU-Livewerte im 5-s-Takt, CPU-Verlauf und RAPL über monotone Messintervalle. Veraltete Werte werden eindeutig markiert; NVIDIA-DKMS-Header bei Standard-Kernel-Updates abgesichert.

**[Vollständige Versionshistorie](proxmox/HISTORY.md)**
