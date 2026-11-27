# RISC-V Linux Bring-Up Guide (`XC7K325T-2FFG676`)

Booting standard **RISC-V Linux** requires an MMU-capable processor (`RV32IMA` + `Sv32` MMU, or `RV64GC` + `Sv39`), standard interrupt controllers (`CLINT` + `PLIC`), `OpenSBI`, a compiled Device Tree (`.dtb`), and `1 GB DDR3L`.

## Architecture Overview

1. **Custom Bare-Metal Baseline (`rtl/`)**:
   - Includes `rv32i_core.v`, `clint.v` (`0x0200_0000`), `plic.v` (`0x0C00_0000`), `ddr3_mig_bridge.v` (`0x8000_0000`), `eth_mac.v` (`0x1000_1000`), and `usb_ctrl.v` (`0x1000_2000`).
2. **Linux-Capable SoC Target (`litex/xc7k325t_linux.py`)**:
   - Uses **VexRiscv-SMP (`linux` variant: `RV32IMA` + `Sv32` MMU + L1 I/D Cache)** targeting `xc7k325t-ffg676-2` with `G22` 50 MHz clock and `E21` reset.
3. **Device Tree & OpenSBI (`dts/`, `linux/`)**:
   - `dts/xc7k325t_riscv_linux.dts`: Defines `rv32ima` CPU, `1 GB` DDR3L (`0x80000000`), `CLINT`, `PLIC`, `UART`, `Ethernet`, and `USB`.
   - `linux/build_opensbi_linux.sh`: Compiles `xc7k325t.dtb` and `OpenSBI` (`fw_jump.bin`) for `RV32IMA`.

## Quick Commands

```bash
# 1. Install Linux cross-toolchain & device-tree compiler
sudo apt install -y gcc-riscv64-linux-gnu device-tree-compiler qemu-system-misc

# 2. Compile Device Tree & OpenSBI
make linux_build

# 3. Generate LiteX VexRiscv-Linux SoC & Vivado project
python3 litex/xc7k325t_linux.py --build

# 4. Program FPGA & open serial console (/dev/ttyACM0 @ 115200)
make prog
```
