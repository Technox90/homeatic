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
for script in (m.IPV6_UNIT_SCRIPT,m.IPV6_NM_SCRIPT):
    subprocess.run(["sh","-n"],input=script,text=True,check=True)
    assert "ip -6 addr flush" not in script
    assert "nmcli connection down" not in script
assert "ipv6.method" in m.IPV6_NM_SCRIPT
assert "dadfailed" in m.IPV6_UNIT_SCRIPT
print("IPv6 offline checks: OK")
