#!/usr/bin/env python3
"""Offline IPv6 address and guest selection regression checks."""
from pathlib import Path
from importlib.machinery import SourceFileLoader
import importlib.util
import subprocess
from unittest.mock import patch

path=Path(__file__).resolve().parents[1]/"tools/proxmox-managed-updates"
loader=SourceFileLoader("managed",str(path))
spec=importlib.util.spec_from_loader(loader.name,loader)
m=importlib.util.module_from_spec(spec)
loader.exec_module(m)

cfg=m.ipv6_config("fd12:3456:789a::/64","vmbr0","100")
assert m.ipv6_address(cfg,103)=="fd12:3456:789a::103/64"
assert m.ipv6_address(cfg,111)=="fd12:3456:789a::111/64"
for prefix in ("2001:db8::/64","fd12::/48","fd12::1/64","192.0.2.0/24"):
    try: m.ipv6_config(prefix,"vmbr0","100")
    except ValueError: pass
    else: raise AssertionError(prefix)
def mock(args):
    data={
        ("pvesh","get","/nodes","--output-format","json"):'[{"node":"pve"}]',
        ("ip","link","show","dev","vmbr0"):"",
        ("pct","list"):"VMID Status Lock Name\n103 running pihole\n104 stopped other\n",
        ("pct","config","103"):"net0: name=eth0,bridge=vmbr0,ip=192.0.2.103/24,type=veth\n",
        ("pct","config","104"):"net0: name=eth0,bridge=vmbr1,type=veth\n",
        ("qm","list"):"VMID NAME STATUS MEM(MB)\n101 ha running 4096\n",
        ("qm","config","101"):"net0: virtio=BC:24:11:00:00:01,bridge=vmbr0\n",
    }
    return data[tuple(args)]
with patch.object(m,"ipv6_output",side_effect=mock):
    assert m.ipv6_targets(cfg)==[
        ("host",100,"running","vmbr0",""),
        ("CT",103,"running","eth0",""),
        ("VM",101,"running","","bc:24:11:00:00:01"),
    ]
subprocess.run(["sh","-n"],input=m.IPV6_UNIT_SCRIPT,text=True,check=True)
assert "ip -6 addr flush" not in m.IPV6_UNIT_SCRIPT
assert "dadfailed" in m.IPV6_UNIT_SCRIPT

# Single QGA commands, idempotency, preservation of SLAAC and other addresses.
import json
from unittest.mock import Mock
ADDR = "fd12:3456:789a::101/64"
OTHER = "fd12:3456:789a::999/64"
UUID = "98bb58f8-f35c-4b85-b207-67f87fc6bf4e"
MAC = "bc:24:11:00:00:01"
IFACE = "enp6s18"
class Guest:
    def __init__(self, stored=(), active=(), method="auto", failure=None):
        self.stored = list(stored)
        self.active = list(active)
        self.method = method
        self.failure = failure
        self.calls = []
    def cmd(self, gid, *args):
        assert gid == 101
        self.calls.append(args)
        if args == ("ping",):
            if self.failure == "ping":
                raise subprocess.TimeoutExpired("ping", 15)
            return ""
        assert args == ("network-get-interfaces",)
        return json.dumps([{"name": IFACE, "hardware-address": MAC.upper()}])
    def exec(self, gid, *args):
        assert gid == 101 and args[0] in ("nmcli", "ip")
        self.calls.append(args)
        if args == ("nmcli","-t","-f","UUID,DEVICE","connection","show","--active"):
            return UUID+":"+IFACE+"\n"
        if args == ("nmcli","-g","ipv6.method","connection","show","uuid",UUID):
            return self.method+"\n"
        if args == ("nmcli","--escape","no","-g","ipv6.addresses","connection","show","uuid",UUID):
            return ",".join(self.stored)+"\n"
        if args == ("ip","-o","-6","addr","show","dev",IFACE):
            return "\n".join("2: "+IFACE+" inet6 "+a+" scope global" for a in self.active)
        if args == ("nmcli","connection","modify","uuid",UUID,"+ipv6.addresses",ADDR):
            self.stored.append(ADDR)
            if self.failure == "modify":
                raise subprocess.TimeoutExpired("modify", 35)
            return ""
        if args == ("nmcli","device","reapply",IFACE):
            self.active = self.stored[:]
            return "Connection successfully reapplied"
        raise AssertionError(args)
def sync(g):
    with patch.object(m,"ipv6_qga_command",side_effect=g.cmd), patch.object(m,"ipv6_qga_exec",side_effect=g.exec), patch.object(m.time,"sleep"):
        return m.ipv6_vm_sync(101,MAC,ADDR)
g=Guest([OTHER],[OTHER])
assert "aktiv und gespeichert" in sync(g)
assert g.stored == [OTHER, ADDR] and g.active == [OTHER, ADDR]
assert g.calls.count(("nmcli","device","reapply",IFACE)) == 1
g.calls.clear()
assert "bereits" in sync(g)
assert not any("modify" in args or "reapply" in args for args in g.calls)
g=Guest([ADDR],[])
sync(g)
assert not any("modify" in args for args in g.calls)
assert ("nmcli","device","reapply",IFACE) in g.calls
for g in (Guest(method="manual"),Guest(failure="ping"),Guest(failure="modify")):
    try: sync(g)
    except (ValueError,subprocess.TimeoutExpired): pass
    else: raise AssertionError("unsafe guest must stop")
    assert not any("reapply" in args for args in g.calls)
    if g.failure != "modify":
        assert not any("modify" in args for args in g.calls)
proc=Mock(stdout=json.dumps({"exitcode":0,"exited":1,"out-data":"ok"}))
with patch.object(m.subprocess,"run",return_value=proc) as call:
    assert m.ipv6_qga_exec(101,"nmcli","device","reapply",IFACE)=="ok"
    assert call.call_args.args[0]==["qm","guest","exec","101","--","nmcli","device","reapply",IFACE]
# Fresh HAOS image address output is bridge-specific and silent if paused.
import io
with patch.object(m.IPV6_CONF.__class__,"exists",return_value=False), patch.object(m,"ipv6_load") as load:
    buf=io.StringIO()
    with m.contextlib.redirect_stdout(buf):
        assert m.ipv6_cli(["--ipv6-install-address","101","vmbr0"])==0
    assert buf.getvalue()=="" and not load.called
with patch.object(m.IPV6_CONF.__class__,"exists",return_value=True), patch.object(m,"ipv6_load",return_value=cfg), patch.object(m,"ipv6_targets",return_value=[]):
    buf=io.StringIO()
    with m.contextlib.redirect_stdout(buf):
        assert m.ipv6_cli(["--ipv6-install-address","101","vmbr1"])==0
        assert m.ipv6_cli(["--ipv6-install-address","101","vmbr0"])==0
    assert buf.getvalue()==ADDR+"\n"
print("IPv6 offline checks: OK")
