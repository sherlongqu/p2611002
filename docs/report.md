# Kintex-7 XC7K325T Core Board: Hardware Bring-Up, SoC Architecture & RISC-V Linux Report

**Date:** November 28, 2026  
**Target Device:** Xilinx Kintex-7 `XC7K325T-2FFG676`  
**Status:** JTAG Pipeline Verified; Bare-Metal SoC + LiteX `VexRiscv-SMP` Linux Stack (`OpenSBI` + `Linux v6.6` + `BusyBox`) Implemented

---

## 1. Executive Summary

This report documents the hardware bring-up, JTAG/UART programming infrastructure, and RTL/firmware/Linux software stack for a **Xilinx Kintex-7 XC7K325T-2FFG676** FPGA core board. A **Raspberry Pi 4B (4GB RAM, `aarch64`)** acts as the local hardware-lab host via a **WCH CH347** USB-to-UART+JTAG adapter, handling JTAG bitstream/Flash programming, serial console monitoring, OpenSBI/Linux/Initramfs compilation, and pre-synthesis RTL simulation, while an `x86_64` workstation handles Vivado synthesis, place-and-route, and MIG IP generation.

---

## 2. Core Board Hardware Architecture & Verified Pinout

| Subsystem | Component / Specification | Verified Bank / Pins (from Schematic) |
| :--- | :--- | :--- |
| **FPGA Core** | Xilinx Kintex-7 `XC7K325T-2FFG676` | `idcode 0x3651093`, `irlength 6` |
| **System Clock** | 50 MHz active crystal oscillator (`X1`, `33Ω` series) | `G22` (`IO_L13P_T2_MRCC_14`, Bank 14, `LVCMOS33`) |
| **Reset Button** | `SW1` tactile switch (active-low, `10kΩ` pull-up) | `E21` (`IO_L9P_T1_DQS_14`, Bank 14, `LVCMOS33`) |
| **User LEDs** | 3 × onboard LEDs (`LED1`–`LED3`) | `B26` (`led[0]`), `C26` (`led[1]`), `D26` (`led[2]`) (Bank 14) |
| **QSPI Flash** | Micron `MT25QL128` (128 Mb / 16 MB) | `CS=C23`, `D0=B24`, `D1=A25`, `D2=B22`, `D3=A22`, `SCK=C8` |
| **JTAG Header** | 6-Pin 2.54mm header `H1` (`PZ254V-11-06P`) | `TCK=L8`, `TMS=N8`, `TDI=R6`, `TDO=R7` (Bank 0) |
| **DDR3L DRAM** | 2 × Micron `MT41K256M16TW-107:P` (8 Gb / 1 GB, 32-bit) + `TPS51206` VTT/VREF | Bank 32 (`DQ[31:0]`, `DQS[3:0]`, `DM[3:0]`) & Bank 33 (`A[14:0]`, `BA[2:0]`, ctrl), `1.5V` |
| **Power Input** | `CH221K` Type-C power isolation + `HX TYPE-C 6P` | Power-only Type-C receptacle (no USB data lines) |
| **Expansion** | 2 × 120-Pin B2B connectors (`5177984-5`, `FPC1` & `FPC2`) | Carrier board I/O (UART, RGMII Ethernet, USB, MGTs) |

---

## 3. Host Environment & JTAG Programming Pipeline

- **Lab Host**: Raspberry Pi 4B (4GB RAM, 64-bit Debian GNU/Linux 13, `aarch64`).
- **WCH CH347 (`1a86:55dd`)**:
  - **UART**: `cdc_acm` (`/dev/ttyACM0`, `dialout` group).
  - **JTAG**: Non-root `libusb` access via `/etc/udev/rules.d/99-ch347.rules` (`MODE="0666"`).
- **`openFPGALoader v1.2.0`**: Built from source with `CH347`, `Xilinx`, and `XVC` support (`spiOverJtag_xc7k325tffg676.bit.gz`).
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

## 4. Two-Track SoC & RISC-V Linux Architecture

### 4.1 LiteX Linux Track (`litex/xc7k325t_linux.py`)
Designed to boot standard **RISC-V Linux (`RV32IMA` + `Sv32` MMU)**:
- **CPU**: `VexRiscv-SMP` (`linux` variant with MMU, L1 caches, CLINT, and PLIC).
- **Memory**: `s7ddrphy.K7DDRPHY` + `MT41K256M16` (`add_sdram`, enabled via `--with-ddr3`) clocked via `S7MMCM` + `S7IDELAYCTRL` (200 MHz).
- **Peripherals & DTS**: `LiteUART` serial, `LedChaser` (`B26/C26/D26`), and automatic Linux Device Tree generation (`build/litex/rv32.dts` via `litex_json2dts_linux`).

### 4.2 Custom Bare-Metal SoC Track (`rtl/`)
Used for standalone peripheral bring-up and RTL simulation (`tb_soc.v`, `tb_eth_mac.v`, `tb_usb.v`):
- **CPU & Base Peripherals**: `rv32i_core.v` (non-MMU RV32I), `bram.v` (64 KB), `uart_tx.v`/`uart_rx.v`, `clint.v`, `plic.v`.
- **DDR3L MIG Bridge (`ddr3_mig_bridge.v`, `mig_native_sim.v`)**: 2-FF CDC bridge to 256-bit Xilinx MIG 7-Series Native UI (`0x8000_0000 – 0xBFFF_FFFF`).
- **Gigabit Ethernet RGMII MAC (`eth_mac.v`, `eth_rgmii_if.v`, `eth_crc32.v`, `eth_mdio.v`)**: `ODDR`/`IDDR` RGMII, IEEE 802.3 CRC-32, Clause 22 MDIO, and ARP/ICMP Ping firmware (`fw/eth_driver.c`).
- **USB 1.1 Full-Speed Controller (`usb_fs_phy.v`, `usb_ctrl.v`)**: 48 MHz 4×-oversampling soft-PHY and EP0 device enumeration firmware (`fw/usb_driver.c`).

---

## 5. End-to-End Linux Software Build (`linux/build_opensbi_linux.sh`)

The 5-stage build script produces all boot artifacts in `build/linux/`:
1. **`rv32.dtb`**: Compiled from LiteX-generated `build/litex/rv32.dts` (or fallback `dts/xc7k325t_riscv_linux.dts`).
2. **`opensbi.bin`**: OpenSBI `generic` platform (`PLATFORM_RISCV_XLEN=32`, `PLATFORM_RISCV_ISA=rv32ima`, embedded `FW_FDT_PATH`).
3. **`Image`**: Linux `v6.6` kernel built with `rv32_defconfig` + `CONFIG_SERIAL_LITEUART_CONSOLE=y` + `CONFIG_BLK_DEV_INITRD=y`.
4. **`rootfs.cpio.gz`**: Static BusyBox `1_36_stable` initramfs mounting `/proc`, `/sys`, `/dev` and launching `/bin/sh`.
5. **`boot.json`**: Memory load map (`Image @ 0x40000000`, `rv32.dtb @ 0x40ef0000`, `opensbi.bin @ 0x40f00000`, `rootfs.cpio.gz @ 0x41000000`).

---

## 6. Remaining Hardware Pin Assignments Before Board Boot

1. **Bank 32/33 DDR3L Pins**: Replace `TODO_*` placeholders in `litex/xc7k325t_linux.py` (`_io["ddram"]`) with the exact Bank 32/33 pin names from the core board schematic (or place `mig_7series_0.xci` in `build/ip/mig_7series_0/` for the bare-metal `rtl/` track).
2. **Carrier Board Pins**: Update `serial` (`tx`/`rx`) in `litex/xc7k325t_linux.py` and `uart_*`/`eth_*`/`usb_*` in `constraints/xc7k325t_core.xdc` to match the `FPC1`/`FPC2` carrier board schematic.
