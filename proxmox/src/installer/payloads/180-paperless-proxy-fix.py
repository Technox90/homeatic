from pathlib import Path
import os
import re

path = Path("/opt/paperless/docker-compose.yml")
text = path.read_text(encoding="utf-8")
ip = os.environ["PAPERLESS_PUBLIC_IP"].strip()

external_consume = (
    "/mnt/paperless-storage/" in text
    and ":/usr/src/paperless/consume" in text
)

wanted = {
    "PAPERLESS_URL": f'"https://{ip}"',
    "PAPERLESS_PROXY_SSL_HEADER": """'["HTTP_X_FORWARDED_PROTO", "https"]'""",
    "PAPERLESS_TRUSTED_PROXIES": '"127.0.0.1"',
    "PAPERLESS_ALLAUTH_TRUSTED_CLIENT_IP_HEADER": '"X-Real-IP"',
    "PAPERLESS_CONSUMER_POLLING_INTERVAL": '"10"' if external_consume else '"0"',
}

existing_url = re.search(r"(?m)^ {6}PAPERLESS_URL:[ \t]*(.+)$", text)
if existing_url and existing_url.group(1).strip() not in ("", '""', "''"):
    wanted["PAPERLESS_URL"] = existing_url.group(1).strip()

original = text
for key in wanted:
    text = re.sub(
        rf"(?m)^\s{{6}}{re.escape(key)}:\s*.*\n?",
        "",
        text,
    )

 # Preserve explicitly configured CSRF, allowed hosts and CORS settings.

anchor = re.search(
    r'(?m)^(\s{6}PAPERLESS_SECRET_KEY:\s*.*)$',
    text,
)

if not anchor:
    raise SystemExit(
        "FEHLER: PAPERLESS_SECRET_KEY-Anker nicht gefunden."
    )

block = "\n".join(
    f"      {key}: {value}"
    for key, value in wanted.items()
)

text = (
    text[:anchor.end()]
    + "\n\n"
    + block
    + text[anchor.end():]
)

if text != original:
    from datetime import datetime
    import shutil
    backup = path.with_name(path.name + ".pre-v155-" + datetime.now().strftime("%Y%m%d-%H%M%S-%f"))
    shutil.copy2(path, backup)
    path.write_text(text, encoding="utf-8")
