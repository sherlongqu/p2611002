# Toolchain & Environment Setup

This document describes the hardware-lab host setup and FPGA JTAG/UART programming toolchain for the **XC7K325T-2FFG676** core board.

## 1. Host Environment

- **Hardware**: Raspberry Pi 4B (4GB RAM)
- **OS**: 64-bit Debian GNU/Linux 13 (`trixie`, `aarch64`)
- **Build Dependencies**: `git`, `g++`, `cmake`, `pkg-config`, `libusb-1.0-0-dev`, `libftdi1-dev`, `zlib1g-dev`

## 2. CH347 USB-to-UART+JTAG Setup

- **USB Device**: `1a86:55dd` (`QinHeng Electronics USB To UART+JTAG`)
- **UART Interface**: Bound to `cdc_acm` (`/dev/ttyACM0`), accessible by users in the `dialout` group.
- **JTAG Interface**: Non-root `libusb` access configured via `/etc/udev/rules.d/99-ch347.rules`:
  ```udev
  SUBSYSTEM=="usb", ATTR{idVendor}=="1a86", ATTR{idProduct}=="55dd", MODE="0666"
  ```

## 3. openFPGALoader (`v1.2.0`)

Built from source with `CH347`, `Xilinx`, and `XVC` support enabled (including `spiOverJtag_xc7k325tffg676.bit.gz` for QSPI Flash programming):

```bash
cmake .. -DCMAKE_INSTALL_PREFIX=$HOME/.local
make -j3 && make install
```

### JTAG Chain Verification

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

## 4. Hybrid Synthesis & Debug Workflow

- **RTL Simulation**: Pre-synthesis verification on the Raspberry Pi 4B (`verilator`, `iverilog`, `cocotb`).
- **Synthesis & Implementation**: Vivado batch-mode synthesis and place-and-route on an `x86_64` workstation.
- **Hardware Debug**: Bitstream loading and QSPI Flash programming via `openFPGALoader`, serial console via `/dev/ttyACM0`, and XVC (`xvcd-ch347`) for remote Vivado Hardware Manager / ILA waveform capture.
