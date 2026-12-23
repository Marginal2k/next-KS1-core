#!/usr/bin/env python3
"""Check that entity `machine` keeps exactly the port list of entity `zxnext`.

ks1_top.vhd instantiates `entity work.machine` with the port map written for
`zxnext`, so every machine implementation must match it port for port
(name, direction, type). Extra generics with defaults are allowed.

usage: python -I tools/check_machine_ports.py [machine.vhd ...]
       (default: every rtl/machine/*.vhd that declares entity machine)
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
ZXNEXT = ROOT / "ref/ZX_Spectrum_Next_FPGA/cores/zxnext/src/zxnext.vhd"


def ports(text: str, entity: str) -> list[tuple[str, str, str]]:
    m = re.search(rf"^\s*entity\s+{entity}\s+is(.*?)^\s*end\s+entity", text, re.S | re.M | re.I)
    if not m:
        raise SystemExit(f"entity {entity} not found")
    body = re.sub(r"--[^\n]*", "", m.group(1))
    pm = re.search(r"\bport\s*\((.*)\)\s*;", body, re.S | re.I)
    out = []
    for decl in pm.group(1).split(";"):
        decl = " ".join(decl.split())
        if not decl:
            continue
        mm = re.match(r"(\w+)\s*:\s*(in|out|inout|buffer)\s+(.+)", decl, re.I)
        if not mm:
            raise SystemExit(f"cannot parse port: {decl!r}")
        out.append((mm.group(1).lower(), mm.group(2).lower(), re.sub(r"\s+", "", mm.group(3).lower())))
    return out


def main() -> int:
    ref = ports(ZXNEXT.read_text(encoding="latin-1"), "zxnext")
    files = [pathlib.Path(a).resolve() for a in sys.argv[1:]] or [
        p for p in sorted((ROOT / "rtl/machine").rglob("*.vhd"))
        if re.search(r"^\s*entity\s+machine\s+is", p.read_text(encoding="latin-1"), re.M | re.I)
    ]
    rc = 0
    for f in files:
        got = ports(f.read_text(encoding="latin-1"), "machine")
        if got == ref:
            print(f"OK   {f.relative_to(ROOT)}: {len(got)} ports match zxnext")
            continue
        rc = 1
        print(f"FAIL {f.relative_to(ROOT)}")
        rs, gs = dict((p[0], p) for p in ref), dict((p[0], p) for p in got)
        for n in rs.keys() - gs.keys():
            print(f"  missing : {rs[n]}")
        for n in gs.keys() - rs.keys():
            print(f"  extra   : {gs[n]}")
        for n in rs.keys() & gs.keys():
            if rs[n] != gs[n]:
                print(f"  differs : zxnext {rs[n]} / machine {gs[n]}")
        if not (rs.keys() ^ gs.keys()) and [p[0] for p in ref] != [p[0] for p in got]:
            print("  (same ports, different order - fine for named association)")
    return rc


if __name__ == "__main__":
    sys.exit(main())
