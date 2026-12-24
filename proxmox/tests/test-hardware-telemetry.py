#!/usr/bin/env python3
"""Offline fixtures; do not touch a host, actual devices or databases."""
import json
import importlib.machinery
import importlib.util
import pathlib
import tempfile
import unittest
import sys
import types
from unittest.mock import patch

ROOT=pathlib.Path(__file__).resolve().parents[2]

def load(name,path):
    loader=importlib.machinery.SourceFileLoader(name,str(path))
    spec=importlib.util.spec_from_loader(name,loader)
    module=importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module

ping=load("ping",ROOT/"proxmox/tools/proxmox-dashboard-ping")
updater=load("updater",ROOT/"proxmox/tools/proxmox-managed-updates")
# The collector is imported only for its pure sensor parser; CI does not need psutil.
try:
    import psutil
except ImportError:
    sys.modules["psutil"]=types.SimpleNamespace(sensors_temperatures=lambda **kw:{})
collector=load("collector",ROOT/"dashboard/collector.py")

class Tests(unittest.TestCase):
    def test_smart(self):
        data={"model_family":"Crucial/Micron Client SSDs","smart_status":{"passed":True},
              "ata_smart_attributes":{"table":[{"id":202,"name":"Percent_Lifetime_Remain","value":98,"raw":{"value":2}}]}}
        self.assertEqual(ping.smart_health(data),{"passed":True,"remaining":98})
        self.assertEqual(ping.smart_health(data,2),{"passed":None,"remaining":None})
        data["model_family"]="Other"
        self.assertIsNone(ping.smart_health(data)["remaining"])
        self.assertEqual(ping.smart_health({"smart_status":{"passed":False}},8)["passed"],False)
        self.assertEqual(ping.smart_health({"nvme_smart_health_information_log":{"percentage_used":7}})["remaining"],93)
        self.assertIsNone(ping.smart_health({})["remaining"])

    def test_smart_identification(self):
        data={"model_name":"CT1000BX500SSD1","smart_status":{"passed":True},
              "ata_smart_attributes":{"table":[{"id":202,"name":"Percent_Lifetime_Remain","value":98,"raw":{"value":2}}]}}
        def reply(args,**kwargs):
            self.assertIn("-i",args)
            return types.SimpleNamespace(stdout=json.dumps(data),returncode=0)
        with patch.object(ping.subprocess,"run",side_effect=reply):
            self.assertEqual(ping.disk_health("/dev/sda"),{"passed":True,"remaining":98})

    def test_gpu_sysfs(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=pathlib.Path(tmp)
            self.assertIsNone(ping.gpu_sample(root))
            dev=root/"0000:03:00.0";hw=dev/"hwmon/hwmon8";hw.mkdir(parents=True)
            for path,value in ((dev/"class","0x030000"),(dev/"vendor","0x10de"),(hw/"temp1_input","43000"),(hw/"fan1_input","902"),(hw/"pwm1","128")):
                path.write_text(value)
            driver=root/"drivers/nouveau";driver.mkdir(parents=True)
            (dev/"driver").symlink_to(driver)
            with patch.object(ping,"command",return_value=None):
                gpu=ping.gpu_sample(root)
            self.assertEqual(gpu["temp"],43)
            self.assertEqual(gpu["fan_rpm"],902)
            self.assertAlmostEqual(gpu["fan_percent"],50,delta=0.3)
            self.assertIsNone(gpu["util"])
            self.assertIsNone(gpu["power_w"])

    def test_gpu_cpu_graphics_identity(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=pathlib.Path(tmp)
            for address,vendor,driver in (
                ("0000:00:02.0","0x8086","i915"),
                ("0000:03:00.0","0x10de","nvidia"),
                ("0000:04:00.0","0x8086","xe"),
            ):
                dev=root/address
                dev.mkdir()
                (dev/"class").write_text("0x030000")
                (dev/"vendor").write_text(vendor)
                (dev/"driver").symlink_to(root/"drivers"/driver)
            models={
                "0000:00:02.0":"Intel Corporation [UHD Graphics 630]",
                "0000:03:00.0":"NVIDIA Corporation [GeForce GTX 1070]",
                "0000:04:00.0":"Intel Corporation [Arc A770]",
            }
            def reply(args):
                if args[0]=="lspci":
                    return types.SimpleNamespace(returncode=0,stdout=args[-1]+" VGA compatible controller: "+models[args[-1]])
                return types.SimpleNamespace(returncode=0,stdout="43, 0, 27, 35.04, 0, 8192")
            with patch.object(ping,"command",side_effect=reply):
                gpu=ping.gpu_sample(root)
            self.assertEqual(gpu["count"],3)
            self.assertEqual(gpu["model"],models["0000:03:00.0"])
            self.assertEqual(gpu["intel_cpu_graphics"],models["0000:00:02.0"])
            self.assertEqual(gpu["power_w"],35.04)

    def test_collector_nouveau(self):
        sample={"nouveau-pci-0300":{"temp1":{"temp1_input":43},"fan1":{"fan1_input":902}}}
        with patch.object(collector,"sensors_json",return_value=sample),patch.object(collector.psutil,"sensors_temperatures",return_value={}):
            hw=collector.hardware_sensors()
        self.assertEqual(hw["amdgpu_temp"],43)
        self.assertIsNone(hw["system_fan_rpm"])

    def test_patch_preserves_local_changes(self):
        new=(ROOT/"dashboard/collector.py").read_text()
        old=new.replace('("amdgpu", "edge", "junction", "nouveau"),','("amdgpu", "edge", "junction"),').replace('\n        and not any(gpu in x["chip"].lower() for gpu in ("nouveau", "amdgpu", "nvidia"))','')
        self.assertEqual(updater.patch_dashboard_collector(old+"\n# local patch\n"),new+"\n# local patch\n")
        self.assertEqual(updater.patch_dashboard_collector(new),new)
        with self.assertRaises(ValueError):updater.patch_dashboard_collector("pass\n")

if __name__=="__main__":unittest.main()
