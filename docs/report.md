# Kintex-7 XC7K325T Core Board: Development & Debugging Workflow Report

**Date:** November 26, 2026  
**Status:** Hardware Bring-up & JTAG Programming Pipeline Verified

---

## 1. Core Board Hardware Architecture

The target hardware platform is a **Xilinx Kintex-7 XC7K325T-2FFG676** FPGA core board equipped with the following onboard subsystems relevant to bring-up, configuration, and debugging:

| Subsystem | Specification | Workflow Relevance |
| :--- | :--- | :--- |
| **FPGA Device** | Xilinx Kintex-7 `XC7K325T-2FFG676` | Main programmable logic fabric (`idcode 0x3651093`) |
| **DRAM** | 2 × Micron `MT41K256M16TW-107:P` DDR3L (8Gb / 1GB total, 32-bit bus) + `TPS51206` termination | Requires Vivado MIG 7-Series IP and bank/VREF constraints |
| **Configuration Flash** | Micron `MT25QL128` QSPI Flash (128Mb / 16MB) | Non-volatile bitstream storage via SPI-over-JTAG |
| **Clocking** | 50 MHz active crystal oscillator (pin `G22`) | Primary board clock source (e.g., PLL/MMCM input for 200 MHz MIG reference clock) |
| **Power Input** | `CH221K` Type-C power isolation + `HX TYPE-C 6P` receptacle | Power-only Type-C interface (no USB data lines) |
| **Expansion & Debug** | 2 × 120-Pin B2B connectors (`5177984-5`, FPC1 & FPC2)<br>1 × 6-Pin 2.54mm JTAG header `H1` (`PZ254V-11-06P`) | Carrier board I/O expansion and direct JTAG access |

---

## 2. Host & Debugger Hardware Connection

A **Raspberry Pi 4B (4GB RAM, `aarch64`, Debian GNU/Linux 13 `trixie`)** acts as the local hardware-lab host connected to the core board via a **WCH CH347** USB-to-UART+JTAG adapter (`1a86:55dd`):

- **UART Channel (Interfaces 0 & 1)**:
  - Bound to the Linux `cdc_acm` kernel driver, exposed at `/dev/ttyACM0` (`/dev/serial/by-id/usb-wch.cn_USB_To_UART+JTAG_0123456789-if00`) for serial debug console access.
- **JTAG Channel (Interface 2)**:
  - Exposed as a vendor-specific USB interface for userspace `libusb` tools.
  - Configured udev rule (`/etc/udev/rules.d/99-ch347.rules`) to grant non-root read/write access (`MODE="0666"`) for `1a86:55dd`.

---

## 3. JTAG Toolchain & Bring-up Verification

### 3.1 `openFPGALoader` Build
Compiled and installed **`openFPGALoader v1.2.0`** from source on the Raspberry Pi 4B with `CH347`, `Xilinx`, and `XVC` support enabled, along with Kintex-7 SPI-over-JTAG flash bridge bitstreams (`spiOverJtag_xc7k325tffg676.bit.gz`).

### 3.2 JTAG Chain Detection
Verified the full physical and software link (`Raspberry Pi 4B → CH347 → H1 Header → XC7K325T`):

```text
$ ~/.local/bin/openFPGALoader -c ch347_jtag --detect
JTAG TCK frequency set to 3.750 MHz

index 0:
	idcode 0x3651093
	manufacturer xilinx
	family kintex7
	model  xc7k325t
	irlength 6
```

### 3.3 Bitstream & Flash Programming Commands
- **Detect FPGA on JTAG chain**:
  ```bash
  openFPGALoader -c ch347_jtag --detect
  ```
- **Load bitstream to FPGA SRAM** (volatile, fast iteration):
  ```bash
  openFPGALoader -c ch347_jtag <design.bit>
  ```
- **Program onboard `MT25QL128` QSPI Flash** (non-volatile):
  ```bash
  openFPGALoader -c ch347_jtag -f --fpga-part xc7k325tffg676 <design.bit>
  ```

---

## 4. Development & Debugging Workflow

Because Xilinx Vivado requires an `x86_64` host and `16–32 GB+` RAM for `XC7K325T` synthesis and place-and-route (especially with DDR3L MIG IP), the workflow splits responsibilities cleanly:

1. **Pre-Synthesis Simulation (Raspberry Pi 4B)**: RTL linting and simulation (`verilator`, `iverilog`, `cocotb`).
2. **Synthesis & Implementation (`x86_64` Workstation)**: Vivado batch-mode synthesis and place-and-route generating `.bit` and `.ltx` (ILA probe) files.
3. **Hardware Programming & Debug (Raspberry Pi 4B + CH347)**:
   - Direct SRAM/QSPI Flash programming via `openFPGALoader`.
   - Serial console monitoring via `/dev/ttyACM0`.
   - **Next Step**: Deploy `xvcd-ch347` to expose an XVC (Xilinx Virtual Cable) bridge so Vivado Hardware Manager on the `x86_64` workstation can connect directly to the core board for live ILA waveform capture.
