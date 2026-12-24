#!/usr/bin/env python3
"""V193: Ping-Verlauf des Dashboard-Ping-Dienstes (30 Minuten, nach Neustart erhalten)."""
import importlib.machinery, importlib.util, json, pathlib, tempfile, time

tool = pathlib.Path(__file__).resolve().parents[1] / "tools" / "proxmox-dashboard-ping"
loader = importlib.machinery.SourceFileLoader("pingtool", str(tool))
spec = importlib.util.spec_from_loader("pingtool", loader)
m = importlib.util.module_from_spec(spec)
loader.exec_module(m)

m.out = pathlib.Path(tempfile.mkdtemp()) / "ping.json"
now = int(time.time())
for i in range(200):
    m.history.append((now - 1990 + i * 10, {"Google": 20.0 + i % 5, "Quad9": None if i % 50 == 0 else 25.0, "Cloudflare": 12.5}))
payload = m.history_payload()
assert len(payload["ts"]) == len(payload["Google"]) == len(payload["Quad9"]), "gleich lange Reihen"
assert all(now - t <= 1800 for t in payload["ts"]), "nur die letzten 30 Minuten"
assert None in payload["Quad9"], "Timeouts bleiben als null erhalten"
m.out.write_text(json.dumps({"history": payload}))
m.history.clear()
m.load_history()
assert len(m.history) == len(payload["ts"]), "Verlauf nach Neustart geladen"
m.out.write_text(json.dumps({"history": {"ts": [now - 7200], "Google": [10]}}))
m.history.clear()
m.load_history()
assert not m.history, "zu alter Verlauf wird verworfen"
print(f"OK: Ping-Verlauf ({len(payload['ts'])} Werte, 30 min) und Neustart-Übernahme")

m.history.append((now+2841,{"Google":1}))
m.history.append((now,{"Google":2}))
payload=m.history_payload()
assert payload["ts"]==[now], "future sample must never be shown after clock correction"
