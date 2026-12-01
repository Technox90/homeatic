from pathlib import Path
import json
import os
import re
import sys

settings_path, helper_path, index_path, css_path, js_path = map(Path, sys.argv[1:6])

name = (os.environ.get("WEBSITE_NAME") or "PVE Hardware Monitor").strip()[:80]
logo = (os.environ.get("LOGO_TEXT") or "PROXMOX").strip()[:24]
style = (os.environ.get("LOGO_STYLE") or "neon").strip().lower()

if not name:
    name = "PVE Hardware Monitor"
if not logo:
    logo = "PROXMOX"
if style not in {"neon", "orbit", "pulse", "minimal"}:
    style = "neon"

try:
    data = json.loads(settings_path.read_text(encoding="utf-8"))
except Exception:
    data = {}

if not isinstance(data, dict):
    data = {}

data["website_name"] = name
data["logo_text"] = logo
data["logo_style"] = style

settings_path.write_text(
    json.dumps(data, ensure_ascii=False, indent=2) + "\n",
    encoding="utf-8",
)

helper = helper_path.read_text(encoding="utf-8")

if '"logo_text": logo_text' not in helper:
    start = helper.find("def apply(payload):")
    pos = helper.find("    settings = {", start)

    if start < 0 or pos < 0:
        raise SystemExit("FEHLER: Settings-Helper apply() nicht gefunden.")

    vars_block = '''    # PVE_DASHBOARD_BRANDING_HELPER_V151
    logo_text = str(
        payload.get("logo_text", current.get("logo_text", "PROXMOX"))
    ).strip()[:24] or "PROXMOX"

    logo_style = str(
        payload.get("logo_style", current.get("logo_style", "neon"))
    ).strip().lower()

    if logo_style not in {"neon", "orbit", "pulse", "minimal"}:
        logo_style = "neon"

'''

    helper = helper[:pos] + vars_block + helper[pos:]

    pos = helper.find("    settings = {", start)
    key = '        "menu_name": menu_name,\n'
    keypos = helper.find(key, pos)

    if keypos < 0:
        raise SystemExit("FEHLER: menu_name im Settings-Helper fehlt.")

    insert = keypos + len(key)
    helper = (
        helper[:insert]
        + '        "logo_text": logo_text,\n'
        + '        "logo_style": logo_style,\n'
        + helper[insert:]
    )

    helper_path.write_text(helper, encoding="utf-8")

html = index_path.read_text(encoding="utf-8")
css = css_path.read_text(encoding="utf-8")
js = js_path.read_text(encoding="utf-8")

html = re.sub(
    r'/\* PVE_DASHBOARD_BRANDING_V(?:150|151|153|154)_BEGIN \*/.*?'
    r'/\* PVE_DASHBOARD_BRANDING_V(?:150|151|153|154)_END \*/\n?',
    '',
    html,
    flags=re.S,
)

css_block = (
    "/* PVE_DASHBOARD_BRANDING_V154_BEGIN */\n"
    + css
    + "\n/* PVE_DASHBOARD_BRANDING_V154_END */"
)

js_block = (
    "/* PVE_DASHBOARD_BRANDING_V154_BEGIN */\n"
    + js
    + "\n/* PVE_DASHBOARD_BRANDING_V154_END */"
)

style_end = html.find("</style>")
if style_end < 0:
    raise SystemExit("FEHLER: </style> für Branding fehlt.")

html = html[:style_end] + css_block + "\n" + html[style_end:]

# Always use a dedicated inline script. External scripts ignore inline content.
# Remove empty blocks left by earlier branding injections and deduplicate the monitor.
html = re.sub(r'<script\b[^>]*\bid="proxmox-branding(?:-v154)?"[^>]*>\s*</script\s*>', '', html, flags=re.I)
monitor_pattern = r'<script\s+defer\s+src="/installer-update-v155\.js"\s*>\s*</script\s*>'
monitor_present = bool(re.search(monitor_pattern, html, re.I))
html = re.sub(monitor_pattern, '', html, flags=re.I)
if len(re.findall(r'</body\s*>', html, re.I)) != 1:
    raise SystemExit("FEHLER: Dashboard body nicht eindeutig.")
branding_tag = '<script id="proxmox-branding">\n' + js_block + '\n</script>\n'
if monitor_present:
    branding_tag += '<script defer src="/installer-update-v155.js"></script>\n'
html = re.sub(r'</body\s*>', lambda m: branding_tag + m.group(), html, count=1, flags=re.I)
index_path.write_text(html, encoding="utf-8")

for marker in (
    "PVE_DASHBOARD_BRANDING_V154",
    "dashboardFixedToolbar",
    "brandMenuToggle",
    'id="randMenuLogo"',
    "/assets/logo.png",
    "/assets/favicon.png",
    "USV Online",
):
    if marker not in html:
        raise SystemExit("FEHLER: Branding-Marker fehlt: " + marker)
