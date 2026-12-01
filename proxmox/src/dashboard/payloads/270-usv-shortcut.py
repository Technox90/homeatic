from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
target = sys.argv[2]
text = path.read_text(encoding="utf-8")

begin = "    # PROXMOX-USV-SHORTCUT-V95-BEGIN\n"
end = "    # PROXMOX-USV-SHORTCUT-V95-END\n"

# Alte verwaltete Version entfernen, damit IP-Änderungen sauber übernommen werden.
text = re.sub(
    r"    # PROXMOX-USV-SHORTCUT-V95-BEGIN\n.*?    # PROXMOX-USV-SHORTCUT-V95-END\n\n?",
    "",
    text,
    flags=re.S,
)

block = (
    begin
    + "    location = /usv {\n"
    + f"        return 302 {target};\n"
    + "    }\n\n"
    + "    location = /usv/ {\n"
    + f"        return 302 {target};\n"
    + "    }\n"
    + end
    + "\n"
)

# In den HTTPS-Server einfügen. Nach TLS-Konfiguration existiert dort der
# normale Dashboard-Proxy 'location /'. Wir nehmen den letzten Treffer, damit
# bei einer optionalen HTTP-Proxy-Konfiguration sicher HTTPS modifiziert wird.
needle = "    location / {\n"
pos = text.rfind(needle)
if pos < 0:
    raise SystemExit("Dashboard nginx: location / nicht gefunden")

text = text[:pos] + block + text[pos:]
path.write_text(text, encoding="utf-8")
