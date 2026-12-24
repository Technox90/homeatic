#!/usr/bin/env python3
"""Offline clock regression: no host changes, no Flask or psutil dependency."""
import importlib.machinery
import importlib.util
import json
import pathlib
import sqlite3
import sys
import tempfile
import types
import unittest
from unittest.mock import patch

ROOT=pathlib.Path(__file__).resolve().parents[2]

def load(name,path):
    loader=importlib.machinery.SourceFileLoader(name,str(path))
    spec=importlib.util.spec_from_loader(name,loader)
    module=importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module

# A minimal Flask transport stub: execute actual endpoint bodies and SQLite queries.
class Response(dict):
    def __init__(self,data):
        super().__init__(data)
        self.headers={}
class Flask:
    def __init__(self,*args,**kw): pass
    def get(self,*args): return lambda fn:fn
    post=get
sys.modules["flask"]=types.SimpleNamespace(Flask=Flask,jsonify=lambda data:Response(data) if isinstance(data,dict) else data,
    request=None,send_from_directory=None)
sys.modules["werkzeug.security"]=types.SimpleNamespace(check_password_hash=None)
sys.modules.setdefault("psutil",types.SimpleNamespace())
collector=load("collector195",ROOT/"dashboard/collector.py")
api=load("api195",ROOT/"dashboard/app.py")
updater=load("updater195",ROOT/"proxmox/tools/proxmox-managed-updates")

class Tests(unittest.TestCase):
    def test_clock_recovery(self):
        with tempfile.TemporaryDirectory() as tmp:
            db=pathlib.Path(tmp)/"metrics.db"
            with patch.object(collector,"DB",db),patch.object(api,"DB",db),patch.object(api.time,"time",return_value=10000),patch.object(api,"live_cpu_pair_v197",return_value=(7.5,44.1)):
                con=collector.connect_db()
                con.executemany("INSERT INTO metrics (ts,cpu_percent,ram_percent,gpu_temp) VALUES (?,?,?,?)",[(9995,7.2,20.5,42),(12841,10.8,5.6,None)])
                con.commit()
                response=api.current()
                self.assertEqual(response["ts"],9995)
                self.assertEqual(response["cpu_live_percent"],7.5)
                self.assertEqual(response["cpu_live_iowait_percent"],44.1)
                self.assertEqual(response["age_s"],5)
                self.assertTrue(response["fresh"])
                self.assertEqual(response["gpu_temp"],42)
                self.assertEqual(response.headers["Cache-Control"],"no-store")
                self.assertEqual(len(api.history("1h")),1)
                self.assertEqual(collector.quarantine_future_metrics(con,10000),1)
                self.assertEqual(collector.quarantine_future_metrics(con,10000),0)
                data=json.loads(con.execute("SELECT payload FROM metrics_clock_quarantine").fetchone()[0])
                self.assertEqual(data["ts"],12841)
                self.assertEqual(data["ram_percent"],5.6)
                with patch.object(api.time,"time",return_value=12850):
                    self.assertEqual(api.current()["ts"],9995,"archived sample must not reappear")
                    self.assertFalse(api.current()["fresh"])
                    self.assertIsNone(api.current()["cpu_live_iowait_percent"])
                con.close()
    def test_cpu_aggregate_delta(self):
        self.assertEqual(collector.cpu_delta({"idle":100},{"idle":101,"user":99}), (99,0))
        self.assertEqual(collector.cpu_delta({"idle":100},{"idle":130,"user":60,"iowait":10,"guest":50}),(60,10))
        self.assertIsNone(collector.cpu_delta({"idle":100},{"idle":1}))
    def test_live_pair_same_interval(self):
        before="cpu 1000 1000 1000 1000 1000 1000 1000 1000 1000 1000"
        after="cpu 1777 1000 1000 5813 5410 1000 1000 1000 9000 9000"
        with patch.object(api,"_cpu_pair_previous_v197",None),patch.object(api,"_cpu_pair_value_v197",None),patch.object(api.time,"monotonic",side_effect=[10,15,15.2,46]),patch.object(api.Path,"read_text",side_effect=[before,after,after,after]):
            self.assertIsNone(api.live_cpu_pair_v197())
            self.assertEqual(api.live_cpu_pair_v197(),(7.77,44.1))
            self.assertEqual(api.live_cpu_pair_v197(),(7.77,44.1))
            self.assertIsNone(api.live_cpu_pair_v197())

    def test_v196_to_v197_migration(self):
        a=(ROOT/"dashboard/app.py").read_text()
        start=a.index("# PVE_METRICS_CPU_IO_V197_BEGIN")
        end=a.index("# PVE_METRICS_CPU_IO_V197_END",start)+len("# PVE_METRICS_CPU_IO_V197_END\n\n")
        old=a[:start]+a[end:]
        c=(ROOT/"dashboard/collector.py").read_text()
        # The old managed update can still safely apply the unchanged V195 block.
        self.assertEqual(updater.patch_dashboard_clock(c,old,c,a),(c,old))
        self.assertEqual(updater.patch_dashboard_cpu_v197(old,a),a)
        self.assertEqual(updater.patch_dashboard_cpu_v197(old+"\n# local\n",a),a+"\n# local\n")
        self.assertEqual(updater.patch_dashboard_cpu_v197(a,a),a)
        with self.assertRaises(ValueError):
            updater.patch_dashboard_cpu_v197(a.replace("Active CPU and I/O wait","local edit",1),a)

    def test_idempotent_patch(self):
        c=(ROOT/"dashboard/collector.py").read_text()
        a=(ROOT/"dashboard/app.py").read_text()
        self.assertEqual(updater.patch_dashboard_clock(c,a,c,a),(c,a))
        self.assertEqual(updater.patch_dashboard_clock(c+"\n# local C\n",a+"\n# local A\n",c,a),(c+"\n# local C\n",a+"\n# local A\n"))
        with self.assertRaises(ValueError):
            updater.patch_dashboard_clock("pass\n",a,c,a)
if __name__=="__main__": unittest.main()
