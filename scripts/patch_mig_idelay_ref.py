#!/usr/bin/env python3
"""Re-apply the IDELAYCTRL reference-clock fix to freshly generated MIG sources.

WHY THIS EXISTS
---------------
With `Reference Clock = Use System Clock`, MIG 4.2 generates

    generate if (REFCLK_TYPE == "USE_SYSTEM_CLOCK")
      assign clk_ref_in = mmcm_clk;     // == sys_clk_i
    ...

i.e. it feeds the *system clock* straight into `IDELAYCTRL` (the instance is
literally named `u_idelayctrl_200`).  That only works when sys_clk is 200 MHz.

This Vivado's MIG GUI always derives the input clock period from the memory
clock (1250 -> 1249 ps, 2000 -> 1999 ps, 2500 -> 2499 ps), so sys_clk ends up at
800/500/400 MHz and IDELAYCTRL is clocked far above the 200 MHz its IDELAYE2
primitives are configured for.  Bitgen then reports 32 x [Timing 38-469] and the
PHY never leaves reset, so `init_calib_complete` can never assert.

The vendor reference project works because its mig_a.prj is
`TimePeriod 1250 / InputClkFreq 200 / 4:1` - a genuine 200 MHz input.

THE PATCH
---------
1. mig_7series_0_mig.v : add `input clk_200_ref`, drive clk_ref_in from it
2. mig_7series_0.v     : carry `clk_200_ref` out to the top level
3. rtl/ddr3_test_top.v : add an MMCM CLKOUT1 = VCO/5 = 200 MHz for that port

Run this after every MIG regeneration (the generated RTL is overwritten).
It is idempotent - re-running it is harmless.

usage: python scripts/patch_mig_idelay_ref.py
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
RTL = os.path.join(REPO, "mig_gen", "mig_7series_0", "user_design", "rtl")
MIG = os.path.join(RTL, "mig_7series_0_mig.v")
WRAP = os.path.join(RTL, "mig_7series_0.v")
TOP = os.path.join(REPO, "rtl", "ddr3_test_top.v")

for path in (MIG, WRAP, TOP):
    if not os.path.isfile(path):
        sys.exit("missing %s (generate the MIG IP and copy it to mig_gen/ first)" % path)

changed = []

# ---- 1) mig_7series_0_mig.v -------------------------------------------------
s = open(MIG, encoding="utf-8", errors="replace").read()
if "clk_200_ref" not in s:
    old = "input                                        sys_clk_i,\n"
    if old not in s:
        sys.exit("could not find the sys_clk_i port in %s" % MIG)
    s = s.replace(
        old,
        old + "input                                        clk_200_ref,   "
              "// local patch: true 200 MHz IDELAYCLK\n",
        1,
    )
    old2 = "      assign clk_ref_in = mmcm_clk;"
    if old2 not in s:
        sys.exit("could not find `assign clk_ref_in = mmcm_clk;` in %s" % MIG)
    s = s.replace(
        old2,
        "      assign clk_ref_in = clk_200_ref;   // local patch: was mmcm_clk (sys_clk)",
        1,
    )
    open(MIG, "w", encoding="utf-8", errors="replace").write(s)
    changed.append("mig_7series_0_mig.v")

# ---- 2) mig_7series_0.v ----------------------------------------------------
s = open(WRAP, encoding="utf-8", errors="replace").read()
if "clk_200_ref" not in s:
    old = "input             sys_clk_i,\n"
    if old not in s:
        sys.exit("could not find the sys_clk_i port in %s" % WRAP)
    s = s.replace(old, old + "input             clk_200_ref,   // local patch\n", 1)
    old2 = ".sys_clk_i                       (sys_clk_i),"
    if old2 not in s:
        sys.exit("could not find the _mig sys_clk_i connection in %s" % WRAP)
    s = s.replace(old2, old2 + "\n     .clk_200_ref                     (clk_200_ref),", 1)
    open(WRAP, "w", encoding="utf-8", errors="replace").write(s)
    changed.append("mig_7series_0.v")

# ---- 3) bring-up top -------------------------------------------------------
s = open(TOP, encoding="utf-8").read()
if "clk_200_ref" not in s:
    s = s.replace(
        "    wire clk_500m;",
        "    wire clk_500m;\n    wire clk_200_ref;   // IDELAYCTRL reference (must be 200 MHz)",
    )
    s = s.replace(
        "        .CLKOUT0_DIVIDE_F   (2.0),      // 500 MHz",
        "        .CLKOUT0_DIVIDE_F   (2.0),      // 500 MHz -> MIG sys_clk\n"
        "        .CLKOUT1_DIVIDE     (5),        // 200 MHz -> MIG IDELAYCTRL ref",
    )
    s = s.replace(
        "        .CLKOUT0  (clk_500m),",
        "        .CLKOUT0  (clk_500m),\n        .CLKOUT1  (clk_200_ref),",
    )
    s = s.replace(
        "        .sys_clk_i           (clk_500m),",
        "        .sys_clk_i           (clk_500m),\n"
        "        .clk_200_ref         (clk_200_ref),",
    )
    open(TOP, "w", encoding="utf-8", newline="\n").write(s)
    changed.append("rtl/ddr3_test_top.v")

if changed:
    print("patched: " + ", ".join(changed))
else:
    print("already patched - nothing to do")
