# Bring-up summary

This round set up the debug path and put the first bitstream on the board. DDR3
calibration did not pass at first; three classes of cause were ruled out one by
one, and the real root cause was found and fixed. The detailed log with evidence
lives in [ddr3-bringup.md](ddr3-bringup.md).

## Status at a glance

| Item | Status | Notes |
| --- | --- | --- |
| JTAG link (CH347) | ✅ works | 3.75 MHz, IDCODE `0x43651093`, BYPASS echo self-test passes |
| XVC bridge (direct from Vivado) | ✅ works | Vivado 2026.2 sees it as `xc7k325t_0` / `xc7k325t` |
| Status-register observation (BSCANE2) | ✅ works | USER1 (IR 0x02) 32-bit status word, read over XVC, no Vivado needed |
| DDR3 MIG IP | ✅ regenerated | 500 MHz / 4:1 / `MT41K256M16XX-107` for this board |
| DDR3 bitstream | ✅ built and on the board | WNS **+0.581 ns**, WHS **+0.053 ns**, setup/hold clean |
| DDR3 calibration | ✅ **passes** | `init_calib_complete = 1`, `app_rdy = 1`, read/write self-test `error_flag = 0`, die temperature 41.3 °C |
| ILA waveforms | ⛔ blocked by licence | the BASIC licence has no `create_debug_core` |

## 1. Debug path (done)

The lab host (Raspberry Pi 4B, aarch64) drives the core board's JTAG through a
CH347 and runs an XVC server on loopback port 2542 (`xvcd_ch347`). Vivado on the
workstation connects to that port through an SSH tunnel, so Hardware Manager can
program and debug the board directly; no hw_server is needed on the Pi.

Measured:

```
open_hw_target -xvc_url 127.0.0.1:2542
→ hw_devices = xc7k325t_0,  IDCODE = 01000011011001010001000010010011 (0x43651093)
```

> The raw IDCODE of this device is `0x43651093` (the top nibble is the die
> stepping); `0x03651093` in the device tables is the same value with that nibble
> masked off. Both are correct.

The bridge carries seven changes against upstream (interface autodetection,
conditional `sys/io.h`, an array overrun, the TMS tail of `writeTDI`, lazy open
per connection, the `-s 0` semantics, re-enumeration by VID/PID). The **TMS tail
of `writeTDI`** is the important one: if TMS is raised on the last bit of a plain
data shift, the TAP leaves Shift-DR early and every data read (ILA and friends)
comes back shifted.

## 2. BSCANE2 status register (instead of an ILA)

The BASIC licence does not allow `create_debug_core`, so `rtl/ddr3_test_top.v`
instantiates a `BSCANE2` (`JTAG_CHAIN(1)` = USER1) that exposes the internal
state as a 32-bit shift register:

| bit | meaning |
| --- | --- |
| 0 | `init_calib_complete` |
| 1 | `error_flag` (read/write mismatch) |
| 2 | `test_led` (read/write self-test passed) |
| 3 | MMCM locked (50 → 500 MHz) |
| 4 | `ui_clk_sync_rst` |
| 5 | `app_rdy` |
| 6 | `app_wdf_rdy` |
| 9:8 | read/write state machine |
| 21:10 | MIG XADC `device_temp` |
| 25:22 | `rd_cnt[3:0]` |
| 31:28 | magic `0x1` |

Read it with `python scripts/bscan_status.py <host> <port>` (TAP reset → IR=0x02
→ 32-bit shift).

## 3. DDR3 status

**Passing.** The earlier failure was caused by MIG feeding the 500 MHz system
clock into an `IDELAYCTRL` that requires 200 MHz: the PHY delay-calibration unit
could not lock and the PHY stayed in reset. The fix is described in the "root
cause and fix" section of [ddr3-bringup.md](ddr3-bringup.md)
(`scripts/patch_mig_idelay_ref.py`). Hypotheses ruled out along the way:

| Hypothesis | How it was ruled out |
| --- | --- |
| VCCAUX_IO / DCI does not match the board supply | 71 pins `VCCAUX_IO HIGH→NORMAL`, `SSTL15_T_DCI→SSTL15`, rebuilt and reflashed, result unchanged |
| `sys_rst` polarity inverted | generated code has `RST_ACT_LOW = 0`; this design drives `~rst_n` (0 = released during normal operation) |
| DDR3 pins mismatched | checked against the core-board schematic: BANK14 (LEDs `B26/C26/D26`, reset `E21`, oscillator `G22`), BANK33 (A1/A2/A4/A7/A9–A14, BA1, RAS, CKE, NRST) and BANK32 (all DQS/DM) all agree |

After the fix: calibration passes at 500 MHz (DDR3-1000) / 4:1, the read/write
self-test `error_flag` stays 0 and the die temperature is 41.3 °C.

## 4. Environment constraints (traps hit on the way)

| Symptom | Cause / handling |
| --- | --- |
| `create_debug_core` rejected | the BASIC licence has no debug core; switched to the BSCANE2 approach |
| reusing the vendor `.xci` fails | that `.xci` targets XC7K70T with an 800 MHz memory clock, outside the allowed range (AR 67179); regenerate for this device in the GUI |
| batch `read_ip` fails | it triggers IP regeneration and reproduces the device-mismatch/file-delivery errors; compile the GUI-generated RTL directly instead |
| `place_design` reports `IO Clock Placer failed` | G22 and the MMCM are not in the same CMT column; apply `CLOCK_DEDICATED_ROUTE FALSE` to `clk_50m_IBUF`, and **only after synthesis** (an XDC read earlier is silently dropped) |
| bitgen reports `DRC RTRES-1` | do not mark the 500 MHz net that goes through BUFG as `BACKBONE` |
| `BACKBONE` in the XDC has no effect | see above: the net name does not exist before synthesis |
| Vivado cannot see the device (`No devices detected`) | appears after raising the XVC TCK to 15 MHz; keep Vivado at 3.75 MHz. If it still fails, restart the XVC service (leftover CH347/USB state after long multi-session use) |

## 5. Reproducing

```bash
# 1) board-level pin constraints (shipped with the repo)
constraints/ddr3_pins.xdc      # 71 DDR3 pins (from the vendor UCF)
constraints/ddr3_test.xdc      # clk G22 / rst E21 / led B26,C26,D26

# 2) generate MIG for this device in the Vivado GUI (settings in docs/ddr3-bringup.md),
#    then put the generated sources in:
#      mig_gen/mig_7series_0/user_design/rtl/**
#      mig_gen/mig_7series_0/user_design/constraints/mig_7series_0.xdc

# 3) build the bitstream
vivado -mode batch -source scripts/build_ddr3_flat.tcl

# 4) program (workstation side, over XVC)
vivado -mode batch -source scripts/program_ddr3.tcl

# 5) read the status register
python scripts/bscan_status.py 127.0.0.1 2542 --loop 3
```

## 6. File index

| File | Purpose |
| --- | --- |
| `rtl/ddr3_test_top.v` | DDR3 bring-up top level (clocks, MIG instance, BSCANE2 status word) |
| `rtl/vendor/ddr3_rw.v` | vendor read/write self-test logic (its built-in ILA instance removed) |
| `constraints/ddr3_pins.xdc` | 71 DDR3 pins |
| `constraints/ddr3_test.xdc` | board clk/rst/led pins |
| `scripts/build_ddr3_flat.tcl` | non-project build flow (MIG RTL as plain sources) |
| `scripts/bscan_status.py` | reads the BSCANE2 status word over XVC |
| `scripts/crosscheck_pins.py` | cross-checks MIG pins against the LiteX pin list |
| `docs/ddr3-bringup.md` | detailed log, evidence, per-hypothesis elimination record |

## 7. Next steps

1. Measure the DDR3 supplies and VREF/VTT;
2. regenerate MIG with a ÷4 input clock (125 MHz) and re-run calibration;
3. once calibration is stable, read the read/write self-test result through the
   existing BSCANE2 path, then consider an ILA (needs a licence) or keep extending
   the self-built observation path.
