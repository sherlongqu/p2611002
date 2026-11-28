#!/usr/bin/env python3
"""Cross-check the DDR3 pinout used by the MIG build against the pin list that
the LiteX target in this repository claims to have verified from the schematic.

  A: mig_gen/mig_7series_0/user_design/constraints/mig_7series_0.xdc
     (the MIG pinout, originally taken from the vendor's K7_DDR3.ucf)
  B: litex/xc7k325t_linux.py  ->  _io["ddram"]

A mismatch on any shared signal means one of the two disagrees with the board.

usage: python scripts/crosscheck_pins.py
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)

XDC = os.path.join(REPO, "mig_gen", "mig_7series_0", "user_design",
                   "constraints", "mig_7series_0.xdc")
LITEX = os.path.join(REPO, "litex", "xc7k325t_linux.py")

if not os.path.isfile(XDC):
    sys.exit("missing %s (generate the MIG IP first)" % XDC)
if not os.path.isfile(LITEX):
    sys.exit("missing %s" % LITEX)

# --- A: the MIG constraints ------------------------------------------------
a = {}
for line in open(XDC, encoding="utf-8", errors="replace"):
    if "PACKAGE_PIN" not in line or "ddr3_" not in line:
        continue
    mp = re.search(r"PACKAGE_PIN\s+([A-Z]{1,2}\d{1,2})", line)
    mo = re.search(r"(ddr3_\w+?)(\[\d+\])?\s*\}?\s*\]", line)
    if mp and mo:
        a[mo.group(1) + (mo.group(2) or "")] = mp.group(1)

# --- B: the LiteX target ---------------------------------------------------
txt = open(LITEX, encoding="utf-8", errors="replace").read()
start = txt.find('"ddram"')
block = txt[start:start + 8000] if start >= 0 else ""
alias = {"clk_p": "ck_p", "clk_n": "ck_n"}
b = {}
for m in re.finditer(r'Subsignal\(\s*"(\w+)"\s*,\s*Pins\("([^"]*)"\)', block):
    name, pins = m.group(1), m.group(2).split()
    name = alias.get(name, name)
    for i, p in enumerate(pins):
        key = "ddr3_%s" % name
        if len(pins) > 1:
            key += "[%d]" % i
        elif name in ("cke", "cs_n", "odt"):
            key += "[0]"
        b[key] = p

print("MIG/XDC ports   : %d" % len(a))
print("LiteX ports     : %d" % len(b))

common = sorted(set(a) & set(b))
diff = [(k, a[k], b[k]) for k in common if a[k] != b[k]]
print("common          : %d" % len(common))
print("MISMATCHED      : %d" % len(diff))
for k, pa, pb in diff:
    print("   %-16s XDC=%-5s LiteX=%-5s" % (k, pa, pb))
print("only in XDC     : %s" % sorted(set(a) - set(b)))
print("only in LiteX   : %s" % sorted(set(b) - set(a)))
