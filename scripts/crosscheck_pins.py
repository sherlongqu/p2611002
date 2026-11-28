#!/usr/bin/env python3
"""Cross-check the DDR3 pinout used for the MIG build against the pin list that
the repo's LiteX target claims to have verified from the schematic."""
import os
import re

W = r"C:\Users\slg\Documents\deepseek-harness\default-workspace\p2611002-work"
XDC = os.path.join(W, "mig_gen", "mig_7series_0", "user_design", "constraints", "mig_7series_0.xdc.orig")
LITEX = os.path.join(W, "litex", "xc7k325t_linux.py")

xdc_lines = open(XDC, encoding="utf-8", errors="replace").read().splitlines()
a = {}
for line in xdc_lines:
    if "PACKAGE_PIN" not in line or "ddr3_" not in line:
        continue
    mp = re.search(r"PACKAGE_PIN\s+([A-Z]{1,2}\d{1,2})", line)
    mo = re.search(r"(ddr3_\w+?)(\[\d+\])?\s*\}?\s*\]", line)
    if not mp or not mo:
        continue
    port = mo.group(1) + (mo.group(2) or "")
    a[port] = mp.group(1)

litex_txt = open(LITEX, encoding="utf-8", errors="replace").read()
start = litex_txt.find('"ddram"')
block = litex_txt[start:start + 8000] if start >= 0 else ""

# LiteX names -> MIG port names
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

print("MIG/XDC ports        :", len(a))
print("LiteX ports          :", len(b))

common = sorted(set(a) & set(b))
diff = [(k, a[k], b[k]) for k in common if a[k] != b[k]]
print("common               :", len(common))
print("MISMATCHED           :", len(diff))
for k, pa, pb in diff:
    print("   %-16s K7_UCF=%-5s LiteX=%-5s" % (k, pa, pb))

print("only in K7_UCF       :", sorted(set(a) - set(b)))
print("only in LiteX        :", sorted(set(b) - set(a)))
