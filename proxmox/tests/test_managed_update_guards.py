#!/usr/bin/env python3
"""Regression tests for the managed IPv6 and Docker timezone guards (mocked host)."""
import contextlib
import io
import json
import os
import pathlib
import re
import runpy
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

source = pathlib.Path(os.environ.get(
    "MANAGED_UPDATES_SOURCE",
    str(pathlib.Path(__file__).resolve().parents[1] / "tools/proxmox-managed-updates"),
))
managed = runpy.run_path(str(source))
GPU = """services:
  ollama:
    deploy:
      resources:
        reservations:
          devices:
            - driver: nvidia
              count: 1
              capabilities: [gpu]
"""

class ManagedGuards(unittest.TestCase):
    def test_windows_vm_skipped_linux_vm_retained(self):
        rows = {
            ("pvesh", "get", "/nodes", "--output-format", "json"): '[{"node":"pve"}]',
            ("ip", "link", "show", "dev", "vmbr0"): "",
            ("pct", "list"): "VMID Status Name\n",
            ("qm", "list"): "VMID NAME STATUS\n101 linux running\n104 windows running\n",
            ("qm", "config", "101"): "ostype: l26\nnet0: virtio=02:00:00:00:00:01,bridge=vmbr0\n",
            ("qm", "config", "104"): "ostype: win10\nnet0: e1000=02:00:00:00:00:02,bridge=vmbr0\n",
        }
        reports = []
        ns = managed["ipv6_targets"].__globals__
        with patch.dict(ns, {"ipv6_output": lambda args: rows[tuple(args)],
                             "report": lambda kind, line: reports.append((kind, line))}):
            targets = managed["ipv6_targets"]({"host_id":100, "bridge":"vmbr0"})
        self.assertEqual([(t[0], t[1]) for t in targets], [("host", 100), ("VM", 101)])
        self.assertTrue(any(kind == "INFO" and "Windows" in line for kind, line in reports))

    def zone_case(self, override, configured, runtime, *, runtime_labels="base"):
        with tempfile.TemporaryDirectory() as temp:
            base=pathlib.Path(temp).resolve()
            main=base/"docker-compose.yml"
            extra=base/"docker-compose.override.yml"
            main.write_text('services:\n  webserver:\n    environment:\n      PAPERLESS_TIME_ZONE: "'+configured+'"\n  ollama:\n    image: ollama/ollama:latest\n')
            if override is not None:
                extra.write_text(override)
            previous=main.read_text()
            calls=[]
            state={"runtime":runtime}
            original_lstat=pathlib.Path.lstat
            def root_lstat(p):
                result=original_lstat(p)
                fields=list(result)
                fields[4]=0
                return os.stat_result(fields)
            def current_zone():
                return re.search(r'PAPERLESS_TIME_ZONE: "([^"]+)"',main.read_text()).group(1)
            def fake_run(args, **kwargs):
                t=tuple(args)
                calls.append(t)
                if t[:3]==("docker","compose","config"):
                    data={"services":{"webserver":{"environment":{"PAPERLESS_TIME_ZONE":current_zone()}},
                                      "ollama":{"image":"ollama/ollama:latest"}}}
                    if override==GPU:
                        data["services"]["ollama"]["deploy"]={"resources":{"reservations":{"devices":[{"driver":"nvidia","count":1,"capabilities":["gpu"]}]}}}
                    answer=json.dumps(data)
                elif t[:3]==("docker","compose","ps"):
                    answer="webserver-id\n"
                elif t[:2]==("docker","inspect"):
                    files=str(main)+((","+str(extra)) if runtime_labels=="combined" else "")
                    answer=json.dumps([{"Config":{"Labels":{"com.docker.compose.service":"webserver",
                         "com.docker.compose.project.working_dir":str(base),
                         "com.docker.compose.project.config_files":files},
                         "Env":["PAPERLESS_TIME_ZONE="+state["runtime"]]}}])
                elif t[:3]==("docker","compose","up"):
                    self.assertEqual(t[-1],"webserver")
                    state["runtime"]=current_zone()
                    answer=""
                else:
                    self.fail("Unexpected subprocess: "+repr(t))
                return subprocess.CompletedProcess(args,0,answer,"")
            script=managed["DOCKER_ZONE_SCRIPT"].replace('directory=="/opt/paperless"', "directory=="+json.dumps(str(base)))
            original_dir=os.getcwd()
            out=io.StringIO()
            status=0
            try:
                with patch.object(pathlib.Path,"lstat",root_lstat), patch.object(os,"chown"), \
                     patch.object(subprocess,"run",fake_run), \
                     patch.object(sys,"argv",["-",str(base),"webserver","Europe/Berlin","PAPERLESS_TIME_ZONE"]), \
                     patch.dict(os.environ,{},clear=True), contextlib.redirect_stdout(out):
                    try:
                        exec(compile(script,"docker-zone-script","exec"),{})
                    except SystemExit as exc:
                        status=exc.code
            finally:
                os.chdir(original_dir)
            self.assertEqual(extra.read_text() if extra.exists() else None,override)
            return status,out.getvalue().strip(),previous,main.read_text(),calls

    def test_current_gpu_override_and_old_base_labels(self):
        status,output,before,after,calls=self.zone_case(GPU,"Europe/Berlin","Europe/Berlin")
        self.assertEqual((status,output,before==after),(0,"CURRENT",True))
        self.assertFalse(any(c[:3]==("docker","compose","up") for c in calls))

    def test_gpu_override_timezone_changed(self):
        status,output,before,after,calls=self.zone_case(GPU,"UTC","UTC",runtime_labels="combined")
        self.assertEqual((status,output),(0,"UPDATED"))
        self.assertIn('PAPERLESS_TIME_ZONE: "Europe/Berlin"',after)
        self.assertEqual(sum(c[:3]==("docker","compose","up") for c in calls),1)

    def test_unknown_override_current_read_only(self):
        status,output,before,after,calls=self.zone_case("services: {}\n","Europe/Berlin","Europe/Berlin")
        self.assertEqual((status,output,before==after),(0,"CURRENT",True))
        self.assertFalse(any(c[:3]==("docker","compose","up") for c in calls))

    def test_unknown_override_never_written(self):
        status,output,before,after,calls=self.zone_case("services: {}\n","UTC","UTC")
        self.assertIn("Unbekannter Compose-Override",status)
        self.assertEqual(before,after)
        self.assertFalse(any(c[:3]==("docker","compose","up") for c in calls))

if __name__=="__main__":
    unittest.main()
