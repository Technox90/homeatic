# Quellen des Installers und des Dashboard-Moduls

Seit V185 werden `proxmox/proxmox.sh` und `proxmox/modules/dashboard.sh`
**nicht mehr direkt bearbeitet**. Beide Dateien werden aus den Modulen in
diesem Ordner erzeugt. Die Hosts laden weiterhin genau diese eine Datei, also
bleiben Self-Update, Schnellinstallation, Releases und gepinnte Module
unverändert.

```text
proxmox/
├── VERSION                  einzige Stelle für die Installer-Version (z. B. V185)
├── build.py                 setzt die Module zusammen (und prüft mit --check)
├── check-pins.py            zeigt veraltete Commit-Pins (Tools, Dashboard-Modul)
├── proxmox.sh               ERZEUGT aus src/installer/
├── modules/dashboard.sh     ERZEUGT aus src/dashboard/
└── src/
    ├── installer/
    │   ├── 010-header.sh … 290-run.sh   Abschnitte in Ausführungsreihenfolge
    │   └── payloads/                    eingebettete Skripte als echte Dateien
    └── dashboard/
        ├── 010-header.sh … 280-step-count.sh
        └── payloads/
```

## Ablauf bei einer Änderung

1. Passendes Modul unter `src/installer/` oder `src/dashboard/` ändern.
   Eingebettete Skripte (Bash/Python) liegen unter `payloads/` und können
   direkt mit Editor, ShellCheck oder Python geprüft werden.
2. Bei einer neuen Version: `proxmox/VERSION` anheben und die Doku wie gewohnt
   pflegen (README, proxmox/README, HISTORY, CHATGPT-HANDOFF).
3. `python3 proxmox/build.py` ausführen und **Quellen und erzeugte Dateien
   gemeinsam committen**. Die CI bricht ab, wenn beide nicht zusammenpassen.
4. Optional: `python3 proxmox/check-pins.py` zeigt, ob Änderungen an Tools
   oder am Dashboard-Modul erst nach einem Pin-Update auf Hosts ankommen.

## Regeln

- Module werden in Dateinamen-Reihenfolge zusammengesetzt. Neue Abschnitte
  bekommen eine freie Nummer dazwischen (z. B. `215-neue-app.sh`), damit
  nichts umbenannt werden muss.
- Jedes Modul muss für sich `bash -n` bestehen (keine offenen Blöcke oder
  Heredocs über Dateigrenzen hinweg).
- `#@embed installer/payloads/datei.sh` als eigene Zeile fügt eine Datei
  wörtlich ein. Nur innerhalb von Heredocs mit festem Delimiter
  (`<<'EOF'`) verwenden, damit der Inhalt unverändert bleibt.
- `@INSTALLER_VERSION@` wird nur im Installer durch `proxmox/VERSION` ersetzt.
- Daten nie per Pipe in `python3 - <<'PY'` geben: Der Heredoc ersetzt stdin,
  die Daten kommen nicht an. Stattdessen Umgebungsvariable oder Argument
  verwenden (siehe V184/V185-Fixes).
