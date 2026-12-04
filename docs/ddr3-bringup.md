# DDR3 bring-up log (XC7K325T-2FFG676)

## Summary

| Item | Status |
| --- | --- |
| DDR3 pins | ✅ 71 pins, taken from the vendor `K7_DDR3.ucf`, converted to `constraints/ddr3_pins.xdc` |
| MIG IP | ✅ regenerated for `xc7k325tffg676-2` inside the Vivado 2026.2 GUI (settings below) |
| bitstream | ✅ `build/ddr3_test.bit` (11.4 MB) |
| Timing | ✅ WNS **+0.581 ns** / WHS **+0.053 ns**, zero setup/hold failures, only two pulse-width warnings |
| Resources | 7,094 LUT / 5,862 FF / 76 IOB |
| On the board | ✅ programmed over XVC (`program_hw_devices`, 4 min 23 s at 3.75 MHz) |
| Calibration | ✅ passes (see "root cause and fix" at the end) |

## Why MIG had to be regenerated

The vendor reference project (`Shipping Documents_K7`) ships a `mig_7series_0.xci`
built for the **XC7K70T**:

```
"DEVICE": [ { "value": "xc7k70t" ... } ]
```

Its memory clock is also 800 MHz (1250 ps), and Vivado 2026.2 has tightened the
allowed range under AR 67179, so it reports
`Memory Time Period (1250 ps) (800 MHz) is not supported for MIG`.

## Configuration of the regenerated MIG (GUI)

| Page | Setting |
| --- | --- |
| Controller Options | Clock Period **2000 ps (500 MHz)**; PHY:Controller **4:1** |
| | Vccaux_io **1.8V** (locked at this frequency, 2.0V not selectable) |
| | Memory Part **MT41K256M16XX-107** (Components, 32-bit) |
| FPGA Options | System Clock **No Buffer**; Reference Clock **Use System Clock** |
| | System Reset Polarity **ACTIVE HIGH** |
| Pin Selection | the 71 pins are inherited from `mig_a.prj`; Validate passes for all of them |
| Generate | **Global** (the non-project flow needs RTL sources, not an OOC DCP) |

In the generated `mig_a.prj`:

```xml
<TimePeriod>2000</TimePeriod>
<PHYRatio>4:1</PHYRatio>
<InputClkFreq>500</InputClkFreq>
```

That means **`sys_clk_i` must be 500 MHz** (MIG's internal MMCM does ×4÷2 → 1 GHz
VCO → 500 MHz PHY + 125 MHz controller). The vendor design used
`<TimePeriod>1250</TimePeriod>` + `<InputClkFreq>200</InputClkFreq>` (clock ÷4).
The two rules differ, so **the clock has to match the generated `InputClkFreq`**,
otherwise the MMCM VCO falls out of range.

## Build flow (non-project, avoiding `read_ip` regeneration)

`read_ip mig_7series_0.xci` in batch mode triggers IP regeneration and reproduces
the k70t/file-delivery errors, so the GUI-generated RTL is compiled as plain
sources instead:

```
test.gen/sources_1/ip/mig_7series_0/mig_7series_0/user_design/rtl/**/*.v   (67 files, excluding *_sim.v)
test.gen/.../user_design/constraints/mig_7series_0.xdc                    (pin/timing constraints)
+ rtl/vendor/ddr3_rw.v  + rtl/ddr3_test_top.v
```

The script is `scripts/build_ddr3_flat.tcl`.

## Two clock waivers that are mandatory

The board only has a 50 MHz oscillator and MIG wants 500 MHz, so the clock path is
an **MMCM → MMCM cascade**, and G22 sits at `IOB_X0Y124`, not in the CMT column the
placer picks. Both rules have to be relaxed explicitly, and **only after
synthesis** (the XDC is parsed before synthesis, so `get_nets clk_50m_IBUF` reports
`No nets matched` and is dropped):

```tcl
set_property CLOCK_DEDICATED_ROUTE FALSE [get_nets clk_50m_IBUF]
```

Do **not** mark a BUFG-driven net such as `clk_500m` as `BACKBONE`: placement
passes, but bitgen fails with `DRC RTRES-1` ("BACKBONE set but no backbone
resources used").

## Observing without an ILA

`create_debug_core` is rejected by the BASIC licence (`[Common 17-3956]`), so the
onboard LEDs were the only indicator:

| LED | Pin | Meaning |
| --- | --- | --- |
| led[0] | **D26** | on = MMCM not locked (should be off) |
| led[1] | **C26** | on = DDR3 calibration not complete (should be off) |
| led[2] | **B26** | blinking = vendor read/write self-test passed (`ddr3_rw.led`, ~5e7 ui_clk period) |

All three off, or led[2] not blinking, means calibration or the read/write path is
broken.

## Known leftovers at that point

- `rtl/vendor/ddr3_rw.v` instantiated an 800-bit `ila_0` probe at the end of the
  file; it was removed because of the licence. The vendor project relies on it for
  waveform capture.
- VCCAUX_IO: the generated `mig_a.prj` says `2.0V` while the Summary page shows
  `1.8V`. If calibration fails, this is the first hardware-voltage hypothesis to
  re-check.
- No ILA means `init_calib_complete` / `error_flag` cannot be read back live; a
  `BSCANE2` status register read over XVC is the alternative (implemented below).

## BSCANE2 status register (replaces the ILA, verified on hardware)

The BASIC licence does not allow `create_debug_core`, so about 40 lines of user
logic in `ddr3_test_top.v` instantiate a `BSCANE2` (`JTAG_CHAIN(1)` = USER1,
IR 0x02) that exposes the internal state as a 32-bit shift register.

Reading it needs no Vivado: `bscan_status.py` does it over XVC:

```
TAP reset -> IR=0x02 -> DR shift 32 -> decode
```

Bit definitions:

| bit | meaning |
| --- | --- |
| 0 | init_calib_complete |
| 1 | error_flag (read/write mismatch) |
| 2 | test_led (vendor pass indicator) |
| 3 | mmcm_locked |
| 4 | ui_clk_sync_rst |
| 5 | app_rdy |
| 6 | app_wdf_rdy |
| 9:8 | read/write state |
| 17:10 | rd_cnt[7:0] |
| 25:18 | wr_addr_cnt[7:0] |
| 31:28 | magic = 0x1 |

First read from the board:

```
raw 0x1000004C
init_calib_complete = 0    <-- DDR3 not calibrated
mmcm_locked         = 1    <-- 500 MHz clock is fine
ui_clk_sync_rst     = 0    <-- controller out of reset
app_rdy             = 0    <-- controller is not accepting commands
```

Conclusion: the clock path is fine, the failure is in the DDR3 PHY calibration.

## TCK and Vivado compatibility (measured)

- Our own short transactions (IDCODE / BSCAN reads) work at **15 MHz**;
- Vivado's hw_server cannot scan the chain at 15 MHz on this board
  (`No devices detected`); its log shows it asks for 10 MHz and gets rounded up to 15;
- the systemd unit therefore keeps **`-s 3750000`** (good for Vivado programming),
  and the rate is raised temporarily when fast register reads are needed.

## Investigation at the time: VCCAUX_IO / DCI

The generated `mig_7series_0.xdc` marks all 71 DDR3 pins `VCCAUX_IO HIGH` (2.0 V,
inherited from the vendor `mig_a.prj`), while the GUI Summary page shows
`VCC_AUX IO : 1.8V` — the two values contradict each other, and DCI termination
requires VCCAUX_IO = 2.0 V.

If the core board actually supplies 1.8 V, the DCI/VREF reference is wrong, which
would explain the calibration failure. Next steps at that point:

1. confirm the measured VCCAUX_IO voltage (schematic or a multimeter on the pin);
2. if 1.8 V: regenerate MIG with VCCAUX_IO = 1.8 V and DCI off, or simply flip
   `VCCAUX_IO HIGH`→`NORMAL` and `SSTL15_T_DCI`→`SSTL15` in `mig_7series_0.xdc`
   as a quick A/B experiment;
3. if 2.0 V: the DCI configuration is fine, so check whether the DDR3 pins really
   match the K70T reference board (this repo's pins come from that board's
   `K7_DDR3.ucf`) and how good the clock is after the fabric MMCM cascade.

## Hypotheses ruled out

| Hypothesis | Method | Result |
| --- | --- | --- |
| VCCAUX_IO / DCI does not match the board supply | 71 pins `VCCAUX_IO HIGH`→`NORMAL`, `SSTL15_T_DCI`→`SSTL15` (DCI off), rebuilt and reflashed | `init_calib_complete` still 0, **ruled out** |
| `sys_rst` polarity inverted | generated code has `parameter RST_ACT_LOW = 0`; this design drives `sys_rst = ~rst_n` | 0 during normal operation = reset released, **ruled out** |
| DDR3 pins disagree with the repo's "verified" list | vendor UCF's 71 pins vs `litex/xc7k325t_linux.py` | 22 comparable signals (all DQS_P/N, DM, BA/CKE/CS/ODT/RAS/CAS/WE/RESET) **match exactly** |

## Diagnostics that could not be done

The plan was to bring MIG's internal `rst_tmp` / `MMCM_Locked_i` out to the BSCAN
status word. **Vivado synthesis does not support hierarchical references across
modules** (`Synth 8-36 ... is not declared`); simulation accepts it, synthesis does
not. Exposing it would require editing the generated IP's ports (3 files), which was
too expensive.

Alternative: use the wrapper's already-exposed `device_temp` (MIG's built-in XADC)
to see whether MIG is alive. Measured, it stays at **0**, because it is only updated
after calibration completes — so it cannot distinguish "PHY in reset" from "PHY
training but failing".

## Operational finding: hw_server occasionally cannot scan the chain

Symptom: our own XVC client reads IDCODE/BSCAN fine, but Vivado's `open_hw_target`
reports `No devices detected`. Workaround: `systemctl --user restart
xvcd-ch347.service` restores it immediately (reproduced once; programming succeeded
after the restart). Suspected leftover CH347/USB state after long multi-session use.

## Next-step candidates at that point

1. **check the DQ/ADDR pins** (only DQS/DM and the control group had been verified):
   extract DQ0-31 and ADDR ball numbers from the core-board IO schematic PDF (not part of this repository) and compare
   them one by one — the only unverified software-side factor that could explain a
   complete calibration failure;
2. **measure the board supplies**: DDR3L 1.35 V/1.5 V, VREF and the VTT termination
   (TPS51206) — hardware causes look exactly the same;
3. if both are fine, consider LiteX/litedram's own DDR3 PHY (the 71 pins are already
   in place) and skip MIG.

## Schematic cross-check

The core-board schematic PDF (5 pages, vector) was read region by region and
compared against `K7_DDR3.ucf`:

### BANK14: this UCF really does describe this board

| Net | Schematic ball | Repo XDC |
| --- | --- | --- |
| LEDs (3) | B26 / C26 / D26 | B26 / C26 / D26 ✅ |
| Reset switch SW1 (R5 10k pull-up) | E21 | E21 ✅ |
| 50 MHz oscillator X1 | G22 | G22 ✅ |

(The earlier suspicion that "the vendor UCF belongs to a K70T board and does not
apply" is **disproved**.)

### BANK33 (address/control): ball numbers match one by one

A1=AA7, A2=AC8, A4=W8, A7=AD8, A9=AA8, A10=W9, A11=Y7, A12=W10, A13=AB7, A14=Y8,
BA1=V9, NRAS=Y11, CKE=Y10, NRST=AF7 — all agree with the UCF. Only A6/A8 were
partially hidden by the symbol frame.

### Conclusion

**DDR3 pin mismatch can be ruled out**: BANK14 (LEDs/reset/oscillator), BANK33
(address/control) and BANK32 (all DQS/DM, cross-checked earlier against the LiteX
list) all agree. The calibration failure is not a pin problem.

### Remaining suspects (by priority)

1. **Input clock topology**: the MIG generated this time has `InputClkFreq=500`
   (= memory clock ÷1), while the vendor design used `InputClkFreq=200`
   (800 MHz ÷4). This design is therefore 50 MHz → MMCM ×20÷2 → 500 MHz → MIG's
   internal MMCM, a two-stage cascade without dedicated clock routing. Regenerating
   MIG so the input is 125 MHz (500÷4) would match the vendor topology.
2. **Board supplies**: measured DDR3L 1.35 V/1.5 V, DDR3_VREF and DDR3_VTT
   (TPS51206).

## Root cause and fix: IDELAYCTRL reference clock

### Symptom

`init_calib_complete` stays 0 while `mmcm_locked = 1` and `ui_clk_sync_rst = 0`:
the clock is locked and the controller is out of reset, only PHY calibration never
finishes.

### Root cause

With `Reference Clock = Use System Clock`, MIG generates:

``````verilog
generate if (REFCLK_TYPE == "USE_SYSTEM_CLOCK")
  assign clk_ref_in = mmcm_clk;      // == sys_clk_i
else
  assign clk_ref_in = clk_ref_i;
endgenerate
``````

In other words it feeds the **system clock straight into `IDELAYCTRL`** (the
instance is even called `u_idelayctrl_200`), so in this mode `sys_clk` must be
**200 MHz**.

But MIG 2026.2 derives the input clock period as "memory clock period − 1"
(1250→1249, 2000→1999, 2500→2499), so IDELAYCTRL received 800/500/400 MHz while
every `IDELAYE2` has `REFCLK_FREQUENCY = 200 MHz`. Bitgen reported 32 messages of:

``````
[Timing 38-469] The REFCLK pin of IDELAYCTRL .../u_idelayctrl_200 has a clock period
of 2.000 ns (500 MHz) but IDELAYE2 ... has REFCLK_FREQUENCY of 200.000 MHz.
``````

IDELAYCTRL cannot lock, the PHY stays in reset, and `init_calib_complete` can never
rise. That explains every earlier dead end where pins, reset polarity and voltage
configuration had already been ruled out.

The vendor project worked because its `mig_a.prj` is
`TimePeriod 1250 / InputClkFreq 200 / 4:1` — the input is exactly 200 MHz.

### Fix

`scripts/patch_mig_idelay_ref.py` (idempotent, **must be re-run after every GUI
regeneration of the IP**):

1. `mig_7series_0_mig.v`: add `input clk_200_ref` and change
   `assign clk_ref_in = mmcm_clk;` to `= clk_200_ref;`
2. `mig_7series_0.v`: pass `clk_200_ref` up to the top level
3. `rtl/ddr3_test_top.v`: add `CLKOUT1 = VCO/5 = 200 MHz` to the MMCM and connect it

### Result

- critical warnings: **32 → 0**
- timing: WNS **+0.631 ns** / WHS **+0.059 ns**, pulse-width violations also gone
- measured on the board (BSCANE2 status word):

``````
init_calib_complete : 1        <- DDR3 calibration passed
app_rdy             : 1        <- controller accepts commands
rw state            : 1(write) -> 3(read), looping
error_flag          : 0        <- read/write comparison clean
device_temp         : 41.3 C   <- MIG's internal XADC is alive
``````

### Conclusion

DDR3L calibration and the vendor read/write self-test pass at 500 MHz
(DDR3-1000, 4:1). Supply voltage, VCCAUX_IO, reset polarity and pinout were all
unrelated to the failure; the real blocker was MIG's IDELAY reference clock
configuration.
