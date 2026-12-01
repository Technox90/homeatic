import json
import os
import sys
import urllib.error
import urllib.request

base = os.environ["PIHOLE_URL"].rstrip("/")
admin = os.environ["PIHOLE_ADMIN_PASS"]

def request(method, path, payload=None, sid=None, timeout=12):
    data = None
    headers = {
        "Accept": "application/json",
        "User-Agent": "Proxmox-Pi-hole-V83/1.0",
    }

    if payload is not None:
        data = json.dumps(payload).encode("utf-8")
        headers["Content-Type"] = "application/json"

    if sid:
        headers["X-FTL-SID"] = sid

    req = urllib.request.Request(
        base + path,
        data=data,
        headers=headers,
        method=method,
    )

    try:
        with urllib.request.urlopen(req, timeout=timeout) as response:
            raw = response.read().decode("utf-8")
            return json.loads(raw or "{}")
    except urllib.error.HTTPError as exc:
        body = exc.read().decode("utf-8", errors="replace")
        raise RuntimeError(
            f"HTTP {exc.code} bei {path}: {body[:500]}"
        ) from exc

# 1. Normale Web/API-Anmeldung -> echte SID
auth = request(
    "POST",
    "/api/auth",
    {"password": admin},
)

session = auth.get("session") or {}
sid = session.get("sid")

if not session.get("valid") or not sid:
    raise RuntimeError(
        "Pi-hole Web/API-Passwort erzeugt keine gültige SID."
    )

# 2. Pi-hole selbst erzeugt Passwort + passenden Hash
app = request(
    "GET",
    "/api/auth/app",
    sid=sid,
).get("app") or {}

password = app.get("password")
app_hash = app.get("hash")

if not password or not app_hash:
    raise RuntimeError(
        "Pi-hole konnte kein App-Passwort erzeugen."
    )

# 3. Den von Pi-hole erzeugten Hash aktivieren
request(
    "PATCH",
    "/api/config",
    {
        "config": {
            "webserver": {
                "api": {
                    "app_pwhash": app_hash,
                    "app_sudo": False,
                }
            }
        }
    },
    sid=sid,
)

# 4. App-Passwort separat verifizieren
import time

last_error = None

for _ in range(4):
    time.sleep(2)

    try:
        verify = request(
            "POST",
            "/api/auth",
            {"password": password},
        )

        verify_session = verify.get("session") or {}

        if (
            verify_session.get("valid")
            and verify_session.get("sid")
        ):
            print(password)
            break

        last_error = RuntimeError(
            "App-Passwort liefert keine gültige SID."
        )

    except Exception as exc:
        last_error = exc
else:
    raise RuntimeError(
        "Erzeugtes Pi-hole App-Passwort konnte nicht "
        f"verifiziert werden: {last_error}"
    )
