#!/usr/bin/env python3
"""PR validation may use pinned ancestors of GitHub's tested merge only."""
import contextlib
import io
import os
import pathlib
import runpy
import types
from unittest.mock import patch

root = pathlib.Path(__file__).resolve().parents[2]
scope = runpy.run_path(str(root / "proxmox/check-pins.py"))
main = scope["main"]
g = main.__globals__
# Use real pin-holder files; mock only Git ancestry and pinned file lookups.
new_pins = set()
for label, holder, pattern, files in g["PINS"]:
    if holder in ("installer/160-dashboard-module.sh", "installer/payloads/100-auto-updater-installer.sh",
                  "dashboard/250-branding.sh", "dashboard/030-install.sh"):
        new_pins.add(g["re"].search(pattern, (g["SRC"] / holder).read_text()).group(1))

def check(env, head_has_main=True, head_has_pin=True):
    def git(*args):
        if args[0] == "merge-base":
            _, _, ancestor, ref = args
            if ancestor == "origin/main" and ref == "HEAD":
                code = 0 if head_has_main else 1
            elif ancestor in new_pins:
                code = 0 if ref == "HEAD" and head_has_pin else 1
            else:
                code = 0
        else:
            code = 0
        return types.SimpleNamespace(returncode=code, stdout=b"")
    def pinned_bytes(sha, path):
        return (root / path).read_bytes() if (root / path).exists() else None
    with patch.dict(os.environ, env, clear=True), patch.dict(g, {"git": git, "pinned_bytes": pinned_bytes}), contextlib.redirect_stdout(io.StringIO()):
        try:
            main()
        except SystemExit as exc:
            return exc.code
    raise AssertionError("missing exit")

pr = {"GITHUB_EVENT_NAME":"pull_request", "GITHUB_REF":"refs/pull/42/merge"}
assert check(pr) == 0
assert check({"GITHUB_EVENT_NAME":"push","GITHUB_REF":"refs/heads/main"}) == 1
assert check({"GITHUB_EVENT_NAME":"pull_request","GITHUB_REF":"refs/heads/topic"}) == 1
assert check(pr, head_has_main=False) == 1
assert check(pr, head_has_pin=False) == 1
print("OK: PR merge ancestors accepted; main and unrelated pins still checked strictly")
