# p2611002

Hardware bring-up, JTAG/XVC programming, and debugging environment for a **Xilinx Kintex-7 XC7K325T-2FFG676** FPGA core board using a **Raspberry Pi 4B (4GB)** and **WCH CH347** USB-to-UART+JTAG adapter.

## Hardware Platform

| Component | Specification |
| :--- | :--- |
| **FPGA Core** | Xilinx Kintex-7 `XC7K325T-2FFG676` (`idcode 0x3651093`) |
| **Onboard DRAM** | 2 × Micron `MT41K256M16TW-107:P` DDR3L (8Gb / 1GB total, 32-bit bus) + `TPS51206` termination |
| **Configuration Flash** | Micron `MT25QL128` QSPI Flash (128Mb / 16MB) |
| **Clock & Power** | 50 MHz active crystal oscillator (pin `G22`), `CH221K` Type-C power isolation (power-only `HX TYPE-C 6P`) |
| **Expansion & Debug** | 2 × 120-Pin B2B connectors (`5177984-5`), 1 × 6-Pin 2.54mm JTAG header `H1` (`PZ254V-11-06P`) |
| **Host** | Raspberry Pi 4B (4GB RAM, `aarch64`) |
| **JTAG / UART Adapter** | WCH CH347 (`1a86:55dd`, USB To UART+JTAG) |

## Quick Start

```bash
# Detect FPGA on JTAG chain
openFPGALoader -c ch347_jtag --detect

# Load bitstream to FPGA SRAM (volatile)
openFPGALoader -c ch347_jtag <design.bit>

# Program onboard MT25QL128 QSPI Flash (non-volatile)
openFPGALoader -c ch347_jtag -f --fpga-part xc7k325tffg676 <design.bit>
```

## Project Status (2026-11)

| Subsystem | Status |
| :--- | :--- |
| JTAG / XVC debug path | Works - Vivado connects to the core board over XVC (`xc7k325t`) |
| On-chip status readout (BSCANE2, no ILA licence needed) | Works - 32-bit status word read over JTAG |
| DDR3 controller (MIG) | Bitstream builds and runs on hardware, timing clean; **PHY calibration does not complete yet** |
| RISC-V SoC / Linux | Sources ready; needs a working DDR3 path |

See the [bring-up summary](docs/bring-up-summary.md) for details.

## Documentation

- [Toolchain & Environment Setup](docs/environment-setup.md)
- [Core Board Bring-up & Debug Workflow Report](docs/report.md)
- [Bring-up Summary (2026-11-28/29)](docs/bring-up-summary.md)
- [DDR3 MIG bring-up log](docs/ddr3-bringup.md)

## License

This project is licensed under the [MIT License](LICENSE).
