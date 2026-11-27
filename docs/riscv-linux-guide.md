# RISC-V Linux Bring-Up Guide (`XC7K325T-2FFG676`)

Booting standard **RISC-V Linux** requires an MMU-capable processor (`VexRiscv-SMP linux` with `RV32IMA` + `Sv32` MMU), `LiteDRAM` (`2 × MT41K256M16TW-107:P`, 1 GB DDR3L), `LiteUART`, `OpenSBI`, a matched Device Tree (`rv32.dtb`), Linux `Image`, and a BusyBox `initramfs`.

## 1. Two SoC Tracks in This Repository

1. **LiteX Linux Track (`litex/xc7k325t_linux.py`) — Recommended for Linux**:
   - Uses `VexRiscv-SMP` (`linux` variant: `RV32IMA` + `Sv32` MMU + L1 I/D caches + CLINT/PLIC).
   - Integrates `s7ddrphy.K7DDRPHY` + `MT41K256M16` (`add_sdram`, `--with-ddr3`) and `LedChaser` (`B26/C26/D26`).
   - Generates `build/litex/csr.json` and `build/litex/rv32.dts` automatically.
2. **Custom Bare-Metal Track (`rtl/`)**:
   - `rv32i_core.v` is a non-MMU RV32I core for bare-metal DDR3L/Ethernet/USB bring-up and simulation (`make sim`, `make sim_eth`, `make sim_usb`).

## 2. Build & Boot Steps

```bash
# 1. Fill in Bank 32/33 DDR3L pins & carrier UART pins in litex/xc7k325t_linux.py
# 2. Generate LiteX SoC, Vivado bitstream, and matched rv32.dts
python3 litex/xc7k325t_linux.py --with-ddr3 --build

# 3. Install Linux build tools & compile DTB + OpenSBI + Linux v6.6 + BusyBox initramfs
sudo apt install -y gcc-riscv64-linux-gnu device-tree-compiler bc bison flex libssl-dev cpio
make linux_build

# 4. Program FPGA and boot Linux over LiteX BIOS + /dev/ttyACM0 (115200)
make prog
```
