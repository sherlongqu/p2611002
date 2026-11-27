# Kintex-7 XC7K325T Core Board: Hardware Bring-Up, SoC Architecture & Debugging Report

**Date:** November 28, 2026  
**Target Device:** Xilinx Kintex-7 `XC7K325T-2FFG676`  
**Status:** JTAG Programming Pipeline Verified; Full RV32I + DDR3L + RGMII Ethernet + USB 1.1 FS RTL & Drivers Implemented

---

## 1. Executive Summary

This report documents the hardware bring-up, JTAG/UART programming infrastructure, and RTL/firmware architecture for a **Xilinx Kintex-7 XC7K325T-2FFG676** FPGA core board. A **Raspberry Pi 4B (4GB RAM, `aarch64`)** acts as the local hardware-lab host via a **WCH CH347** USB-to-UART+JTAG adapter, handling JTAG bitstream/Flash programming, serial console monitoring, and pre-synthesis RTL simulation, while an `x86_64` workstation handles Vivado synthesis, place-and-route, and MIG IP generation.

---

## 2. Core Board Hardware Architecture & Verified Pinout

The core board integrates the FPGA, 1 GB DDR3L memory, 16 MB QSPI configuration Flash, clocking, power management, and high-density board-to-board (B2B) expansion connectors:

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

### 3.1 Host & CH347 Adapter Setup
- **Lab Host**: Raspberry Pi 4B (4GB RAM, 64-bit Debian GNU/Linux 13, `aarch64`).
- **USB-to-UART+JTAG Adapter**: WCH CH347 (`1a86:55dd`, USB 2.0 High-Speed):
  - **UART (Interfaces 0 & 1)**: Bound to `cdc_acm` (`/dev/ttyACM0`, `dialout` group).
  - **JTAG (Interface 2)**: Userspace `libusb` access enabled via `/etc/udev/rules.d/99-ch347.rules` (`MODE="0666"`).

### 3.2 `openFPGALoader` Bring-Up & Verification
Compiled and installed **`openFPGALoader v1.2.0`** from source with `CH347`, `Xilinx`, and `XVC` support enabled, including Kintex-7 SPI-over-JTAG flash helper bitstreams (`spiOverJtag_xc7k325tffg676.bit.gz`).

Verified JTAG chain detection across `Raspberry Pi 4B → CH347 → H1 Header → XC7K325T`:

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

Standard programming commands:
```bash
# Volatile SRAM load (fast iteration)
openFPGALoader -c ch347_jtag build/soc_top.bit

# Non-volatile MT25QL128 QSPI Flash programming
openFPGALoader -c ch347_jtag -f --fpga-part xc7k325tffg676 build/soc_top.bit
```

---

## 4. SoC Architecture & Memory Map

The top-level design (`rtl/soc_top.v`) integrates a 32-bit RV32I softcore with boot BRAM, UART, LED GPIO, DDR3L MIG bridge, Gigabit Ethernet MAC, and USB 1.1 Full-Speed controller:

| Address Range | Size | Peripheral / Memory | Description |
| :--- | :--- | :--- | :--- |
| `0x0000_0000 – 0x0000_FFFF` | 64 KB | Block RAM (`bram.v`) | Boot code, `.rodata`, `.data`, `.bss`, and stack |
| `0x1000_0000` | 4 B | `UART_DATA` | Write: TX byte `[7:0]`; Read: RX byte `[7:0]` + valid `[8]` |
| `0x1000_0004` | 4 B | `UART_STATUS` | Read: `[0]` TX busy, `[1]` RX valid |
| `0x1000_0010` | 4 B | `GPIO_LED` | Read/Write: `[2:0]` onboard LEDs (`B26`, `C26`, `D26`) |
| `0x1000_0020` | 4 B | `DDR3_STATUS` | Read: `[0]` MIG `init_calib_complete` |
| `0x1000_1000 – 0x1000_1FFF` | 4 KB | `ETH_MAC` | Gigabit RGMII MAC registers, MDIO, and 2 KB TX/RX buffers |
| `0x1000_2000 – 0x1000_2FFF` | 4 KB | `USB_CTRL` | USB 1.1 FS controller registers and 256 B TX/RX buffers |
| `0x8000_0000 – 0xBFFF_FFFF` | 1 GB | `DDR3L` | 2 × `MT41K256M16TW-107:P` via MIG 7-Series Native UI |

---

## 5. Subsystem Implementation Details

### 5.1 Clocking (`rtl/clk_gen.v`)
Driven by the 50 MHz `G22` oscillator:
- **`MMCME2_ADV`** (VCO = 1000 MHz): generates `50 MHz` (`clk_sys`), `125 MHz` (`clk_125m`), `125 MHz @ 90°` (`clk_125m_90` for center-aligned RGMII TXC), and `200 MHz` (`clk_200m` for MIG `sys_clk_i`).
- **`PLLE2_ADV`** (VCO = 1200 MHz): generates exact **`48.000 MHz`** (`clk_48m`) for USB 1.1 Full-Speed 4× oversampling.

### 5.2 RV32I Softcore (`rtl/rv32i_core.v`)
- 4-state multi-cycle FSM (`S_FETCH`, `S_EXEC`, `S_MEM_WAIT`, `S_TRAP`) supporting all 37 base RV32I instructions (`LUI`, `AUIPC`, `JAL`, `JALR`, `BRANCH`, `LOAD`/`STORE` byte/half/word, `OP-IMM`, `OP`, `FENCE`, `ECALL`/`EBREAK`).
- Uniform synchronous memory/MMIO handshake (`mem_ready`) supporting both 1-cycle BRAM and multi-cycle CDC peripherals.

### 5.3 DDR3L MIG Native UI Bridge (`rtl/ddr3_mig_bridge.v`, `rtl/mig_native_sim.v`)
- Bridges 32-bit CPU reads/writes to the **256-bit Xilinx MIG 7-Series Native UI** (`app_addr[28:0]`, `app_cmd[2:0]`, `app_wdf_data[255:0]`, `app_wdf_mask[31:0]`, `app_rd_data[255:0]`).
- Implements 2-FF toggle clock-domain crossing (CDC) between `clk_sys` and `ui_clk`, with byte-mask generation (`app_wdf_mask`) and 32-bit word extraction from 256-bit BL8 bursts.
- Includes `mig_native_sim.v` for behavioral simulation and `fw/ddr3_test.c` for calibration polling and pattern verification.

### 5.4 Gigabit Ethernet RGMII MAC (`rtl/eth_*.v`, `fw/eth_driver.c`)
- **Physical Interface (`eth_rgmii_if.v`)**: Uses Kintex-7 `ODDR` and `IDDR` primitives for 125 MHz DDR RGMII TX/RX.
- **MAC Engine (`eth_mac.v`) & CRC-32 (`eth_crc32.v`)**: Dual-clock TX/RX state machines with 2 KB packet buffers, automatic 7-byte preamble + SFD (`0xD5`), minimum 60-byte padding, IEEE 802.3 CRC-32 (`0xEDB88320`, magic residue `0x2144DF1C`), and 12-byte IFG.
- **MDIO (`eth_mdio.v`)**: Clause 22 MDIO master (`2.5 MHz` `MDC`) for PHY reset/configuration.
- **MMIO Register Map (`0x1000_1000`)**: `0x000` `ETH_CTRL`, `0x004` `ETH_STATUS`, `0x008` `ETH_TX_LEN`, `0x00C` `ETH_RX_LEN`, `0x010` `ETH_MDIO_CTRL`, `0x014` `ETH_MDIO_DATA`, `0x800–0xFFF` TX/RX buffer window.
- **Firmware (`fw/eth_driver.c`)**: PHY MDIO init, raw frame TX/RX, and lightweight ARP + ICMP Echo (Ping) responder.

### 5.5 USB 1.1 Full-Speed Controller (`rtl/usb_*.v`, `fw/usb_driver.c`)
- **Soft-PHY (`usb_fs_phy.v`)**: 48 MHz 4×-oversampling DPLL, NRZI encoding/decoding, bit-stuffing/unstuffing, SYNC (`0x80`) and EOP (`SE0`) handling over tristate `usb_dp`/`usb_dm`.
- **Controller (`usb_ctrl.v`)**: CDC between `clk_sys` and `clk_48m`, 256 B TX/RX packet buffers, and D+ pull-up control (`usb_pullup`).
- **MMIO Register Map (`0x1000_2000`)**: `0x000` `USB_CTRL`, `0x004` `USB_STATUS`, `0x008` `USB_TX_LEN`, `0x00C` `USB_RX_LEN`, `0x010` `USB_DEV_ADDR`, `0x800–0x8FF` TX/RX buffer window.
- **Firmware (`fw/usb_driver.c`)**: Device-side EP0 control transfer stack (`SETUP`, `GET_DESCRIPTOR`, `SET_ADDRESS`, `SET_CONFIGURATION`, `ACK`/`NAK`).

---

## 6. Repository Structure & Build Workflow

```text
p2611002/
├── Makefile                    # Unified targets: fw, sim, sim_eth, sim_usb, mig, bit, prog, flash
├── constraints/
│   └── xc7k325t_core.xdc       # Bank 14 pins bound; carrier & MIG placeholders documented
├── docs/
│   ├── environment-setup.md    # Host & JTAG toolchain guide
│   └── report.md               # This technical report
├── fw/
│   ├── start.S, linker.ld      # RV32I bare-metal startup & 64 KB BRAM linker script
│   ├── main.c                  # Boot sequence (DDR3 self-test, ETH Ping, USB EP0, LED heartbeat)
│   ├── ddr3_test.{c,h}         # DDR3L calibration & memory pattern test
│   ├── eth_driver.{c,h}        # RGMII MAC, MDIO, ARP & ICMP Ping driver
│   ├── usb_driver.{c,h}        # USB 1.1 FS device enumeration driver
│   ├── gen_hex.py              # Zero-dependency RV32I firmware.hex generator
│   └── Makefile                # Cross-compile flow (riscv64-unknown-elf-gcc)
├── rtl/
│   ├── clk_gen.v               # MMCM + PLL clock generator
│   ├── rv32i_core.v, bram.v    # RV32I CPU & 64 KB Block RAM
│   ├── uart_tx.v, uart_rx.v    # 115200 bps 8N1 UART
│   ├── ddr3_mig_bridge.v       # CPU <-> MIG Native UI CDC bridge
│   ├── mig_native_sim.v        # Behavioral MIG model for simulation
│   ├── eth_mac.v, eth_rgmii_if.v, eth_crc32.v, eth_mdio.v
│   ├── usb_ctrl.v, usb_fs_phy.v
│   └── soc_top.v               # Top-level SoC integration
├── scripts/
│   ├── gen_mig_ip.tcl          # Vivado MIG 7-Series IP generator
│   └── build_vivado.tcl        # Non-project Vivado batch synthesis & bitstream script
└── tb/
    ├── tb_soc.v                # Full SoC simulation (UART monitor + MIG sim + RGMII loopback)
    ├── tb_eth_mac.v            # Standalone Ethernet MAC RGMII loopback testbench
    └── tb_usb.v                # Standalone USB 1.1 FS controller testbench
```

### Next Steps for On-Board Deployment
1. **Carrier Board Pinout**: Fill in the `FPC1`/`FPC2` pin assignments in `constraints/xc7k325t_core.xdc` for `uart_*`, `eth_*`, and `usb_*` according to the carrier board schematic.
2. **MIG IP Integration**: Place the board-verified `mig_7series_0.xci` into `build/ip/mig_7series_0/` so `scripts/build_vivado.tcl` automatically enables `USE_MIG_IP=1`.
3. **XVC Live Debug**: Deploy `xvcd-ch347` to expose an XVC server for remote Vivado Hardware Manager and ILA waveform capture.
