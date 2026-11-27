# Kintex-7 XC7K325T Core Board: Development & Debugging Workflow Report

**Date:** November 28, 2026  
**Status:** Hardware Bring-up, JTAG Pipeline & Full SoC/Peripheral RTL Implemented

---

## 1. Core Board Hardware Architecture

The target hardware platform is a **Xilinx Kintex-7 XC7K325T-2FFG676** FPGA core board with the following onboard subsystems verified from the schematic:

| Subsystem | Specification | Pin / Bank Notes |
| :--- | :--- | :--- |
| **FPGA Device** | Xilinx Kintex-7 `XC7K325T-2FFG676` | `idcode 0x3651093`, `irlength 6` |
| **Clocking** | 50 MHz active crystal oscillator (`X1`) | `G22` (Bank 14, `LVCMOS33`) |
| **Reset & LEDs** | Active-low button `SW1`, 3 × user LEDs (`LED1`–`LED3`) | `rst_n = E21`, `led[2:0] = B26, C26, D26` (Bank 14) |
| **DRAM** | 2 × Micron `MT41K256M16TW-107:P` DDR3L (1 GB, 32-bit) + `TPS51206` | Bank 32 (DQ/DQS/DM) & Bank 33 (ADDR/BA/CTRL), 1.5V |
| **Configuration Flash** | Micron `MT25QL128` QSPI Flash (128 Mb / 16 MB) | Bank 14 (`C23`, `B24`, `A25`, `B22`, `A22`) + `C8` |
| **Power Input** | `CH221K` Type-C power isolation + `HX TYPE-C 6P` receptacle | Power-only Type-C interface (no USB data lines) |
| **Expansion & Debug** | 2 × 120-Pin B2B connectors (`5177984-5`, FPC1 & FPC2)<br>1 × 6-Pin 2.54mm JTAG header `H1` (`PZ254V-11-06P`) | Carrier board I/O expansion & direct JTAG access |

---

## 2. Host & JTAG/UART Debugging Pipeline

A **Raspberry Pi 4B (4GB RAM, `aarch64`, Debian GNU/Linux 13)** serves as the hardware-lab host connected to the core board via a **WCH CH347** USB-to-UART+JTAG adapter (`1a86:55dd`):

- **UART Channel**: Bound to `cdc_acm` (`/dev/ttyACM0`) for serial console output.
- **JTAG Channel**: Non-root `libusb` access configured via `/etc/udev/rules.d/99-ch347.rules` (`MODE="0666"`).
- **`openFPGALoader v1.2.0`**: Built from source with `CH347`, `Xilinx`, and `XVC` support enabled, including `spiOverJtag_xc7k325tffg676.bit.gz` for QSPI Flash programming.
- **Verified JTAG Chain Detection**:
  ```text
  $ openFPGALoader -c ch347_jtag --detect
  JTAG TCK frequency set to 3.750 MHz
  index 0:
      idcode 0x3651093
      manufacturer xilinx
      family kintex7
      model  xc7k325t
      irlength 6
  ```

---

## 3. Implemented RTL, Firmware & Build Architecture

### 3.1 Clocking & Core SoC (`rtl/`)
- **Clock Generation (`clk_gen.v`)**: `MMCME2_ADV` + `PLLE2_ADV` driven by `G22` (50 MHz) to generate `50 MHz` (`clk_sys`), `48 MHz` (USB), `125 MHz` & `125 MHz @ 90°` (RGMII), and `200 MHz` (MIG `sys_clk_i`).
- **RV32I Softcore (`rv32i_core.v`, `bram.v`, `uart_tx.v`, `uart_rx.v`, `soc_top.v`)**: Multi-cycle RV32I core with 64 KB boot BRAM, 115200 bps UART, and onboard LED GPIO.

### 3.2 DDR3L MIG Native UI Bridge
- **`ddr3_mig_bridge.v` & `mig_native_sim.v`**: Bridges the 32-bit CPU bus (`0x8000_0000 – 0xBFFF_FFFF`) across clock domains (`clk_sys` ↔ `ui_clk`) to the 256-bit Xilinx MIG 7-Series Native UI (`app_addr[28:0]`, `app_wdf_data[255:0]`, `app_rd_data[255:0]`).
- **`fw/ddr3_test.c`**: Firmware self-test verifying `init_calib_complete` and DDR3L read/write integrity.

### 3.3 Gigabit Ethernet RGMII MAC
- **`eth_mac.v`, `eth_rgmii_if.v`, `eth_crc32.v`, `eth_mdio.v`**: Full RGMII (`IDDR`/`ODDR`) Gigabit MAC with 2 KB TX/RX buffers, hardware IEEE 802.3 CRC-32, and Clause 22 MDIO master (`0x1000_1000 – 0x1000_1FFF`).
- **`fw/eth_driver.c`**: PHY initialization via MDIO, raw frame TX/RX, and ARP/ICMP Ping responder.

### 3.4 USB 1.1 Full-Speed Controller
- **`usb_fs_phy.v` & `usb_ctrl.v`**: 48 MHz 4×-oversampled USB 1.1 Full-Speed (12 Mbps) soft-PHY (NRZI, bit-stuffing, SYNC/EOP) and MMIO controller (`0x1000_2000 – 0x1000_2FFF`).
- **`fw/usb_driver.c`**: Device-side control transfer stack (`SETUP`, `GET_DESCRIPTOR`, `SET_ADDRESS`, `SET_CONFIGURATION`).

---

## 4. Verification, Constraints & Next Steps

- **Simulation Testbenches (`tb/`)**:
  - `make sim`: Full SoC simulation (`tb_soc.v`) with behavioral MIG Native UI and RGMII loopback.
  - `make sim_eth`: Standalone Ethernet MAC + RGMII loopback + CRC-32 test (`tb_eth_mac.v`).
  - `make sim_usb`: Standalone USB 1.1 FS controller test (`tb_usb.v`).
- **Remaining Board-Specific Integration**:
  1. Populate carrier-board `FPC1`/`FPC2` pin assignments in `constraints/xc7k325t_core.xdc` for `uart_*`, `eth_*`, and `usb_*`.
  2. Place the board-specific `mig_7series_0.xci` into `build/ip/mig_7series_0/` so `scripts/build_vivado.tcl` enables `USE_MIG_IP=1` during Vivado batch synthesis.
  3. Deploy `xvcd-ch347` for remote Vivado Hardware Manager and ILA waveform capture.
