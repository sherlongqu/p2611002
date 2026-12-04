# LiteX Linux route (VexRiscv-SMP + Sv32)

The hand-written `rtl/soc_top.v` is a bare-metal RV32I core with no MMU, no
privilege levels, no CLINT and no PLIC, so **it cannot run Linux**. Linux runs on
LiteX's VexRiscv-SMP (RV32IMA + Sv32 MMU + L1 I/D caches + CLINT/PLIC).

## 1. Current state

| Stage | Status |
| --- | --- |
| Gateware generation (on the Pi, no Vivado) | **works**, output in `build/litex/gateware/` |
| Bitstream and bring-up | **works** (generated on the Pi, built with Vivado on the Windows host; no `.bit` in this repo) |
| BIOS + serial boot over JTAG | **works**; the 34 MB payload used to take ~24 min at ~23 KiB/s |
| Linux payload in QSPI, `flashboot` | **works**; the BIOS copies the payload into DDR, no host upload needed |
| OpenSBI | **works**, v1.9 prints its full banner |
| DDR3 | **works**, the kernel sees 996 MB of the 1 GB |
| Linux kernel | **works**, 6.6.0, boots to userspace |
| BusyBox userland / shell | **works**, interactive `~ #` on the JTAG console |

The link (CH347 → XVC → BSCANE2), the DDR3 path and the payload delivery are no
longer the bottleneck; the board boots Linux on its own once the bitstream is
configured.

## 2. Host environment (Raspberry Pi 4B, no Vivado)

Everything lives in a venv inside the repo so the system Python stays untouched:

```bash
cd ~/workspace/p2611002
python3 -m venv .venv
. .venv/bin/activate
pip install "git+https://github.com/enjoy-digital/litex" litedram pyserial
pip install meson ninja            # picolibc is built with meson
```

Four `pythondata-*` packages are needed as well. **Note**: this machine's route to
GitHub is unstable and `pip install git+...` fails while cloning the submodules
(VexRiscv / SpinalHDL / picolibc sources). Downloading tarballs and installing them
locally works:

```bash
# 1) VexRiscv-SMP pre-generated Verilog (the submodule is only needed to regenerate it)
git clone --depth 1 https://github.com/litex-hub/pythondata-cpu-vexriscv_smp.git /tmp/vxsmp
pip install --no-deps /tmp/vxsmp

# 2) picolibc: the pythondata package is tiny, its data is a submodule -> fetch the source tarball
curl -L -o /tmp/pclibc-src.tar.gz \
  https://codeload.github.com/litex-hub/picolibc/tar.gz/refs/heads/litex-ppc-cpu-family-alias
mkdir /tmp/pclibc-tree && tar xzf /tmp/pclibc-src.tar.gz -C /tmp/pclibc-tree --strip-components=1
# the pythondata_software_picolibc package body comes from the same repository
curl -L -o /tmp/pclibc-pkg.tar.gz \
  https://codeload.github.com/litex-hub/pythondata-software-picolibc/tar.gz/refs/heads/master
# ... unpack, pip install --no-deps, then symlink the data dir in site-packages to /tmp/pclibc-tree

# 3) compiler_rt the same way (it needs lib/builtins from the source tree)
```

The symlink is what makes this work: LiteX resolves picolibc through
`get_data_mod("software", "picolibc").data_location` and builds it with meson from
`software/libc/Makefile`.

The Linux side also needs `riscv64-linux-gnu-*`, `dtc`, `cpio`, `bison`, `flex`
and `libssl-dev` (`sudo apt install`). Vivado only exists on the Windows host.

## 3. Generating the gateware (on the Pi, no Vivado)

```bash
. .venv/bin/activate
python litex/xc7k325t_linux.py --with-ddr3          # sources only
python litex/xc7k325t_linux.py --with-ddr3 --build  # needs Vivado locally (not available)
```

Output lands in `build/litex/` (`build_info.json` records the LiteX revision and
the build arguments):

| File | Purpose |
| --- | --- |
| `gateware/xc7k325t_linux.v` | SoC top level (~950 KiB) |
| `gateware/VexRiscvLitexSmpCluster_*_Ood_Wm.v` | CPU netlist (Wishbone variant) |
| `gateware/xc7k325t_linux.xdc` | pin LOC for the whole board (G22/E21 + DDR3) plus timing constraints |
| `gateware/xc7k325t_linux_rom.init` | BIOS image (64 KiB ROM region, hex text) |
| `gateware/xc7k325t_linux_sram.init` | SRAM init (may be empty) |
| `csr.csv` / `rv32.dts` | register map and Linux device tree |

`xc7k325t_linux_rom.init` is read by the generated `.v` with `$readmemh`; the
Vivado working directory must contain it, otherwise the ROM synthesises to zeros
and the SoC comes up completely silent.

### Key configuration choices

- **No UART pins**: `uart_name="stream"` leaves one internal UART, and the console
  is implemented by `JtagConsole` on a BSCANE2 chain (§4). LiteX's own
  `jtag_uart`/JTAGPHY is not used because its transmit path never releases a byte
  on this board.
- `VexRiscvSMP.wishbone_memory = True`: the pre-generated netlists only ship
  `Ldw16/32/64/128`, while the native LiteDRAM port of a 32-bit DDR3 is 256 bits
  wide; LiteX itself recommends the Wishbone/L2 path when the PHY does not expose
  byte masks (that is the `..._Ood_Wm` netlist).
- `sys_clk_freq = 100 MHz`; DDR3 uses `s7ddrphy.K7DDRPHY` + `MT41K256M16`
  (2 × MT41K256M16TW-107:P, 32-bit, 1 GB total), 4 phases.
- The pin list matches `constraints/ddr3_pins.xdc` and has been checked against
  the core-board schematic.

## 4. Console: BSCANE2 USER2 (`JtagConsole`)

LiteX's JTAGPHY transmit path does not work on this board (the TX FIFO's valid
stays 1 and the PHY side never pops), so `litex/xc7k325t_linux.py` takes over both
UART streams and exposes a private JTAG chain on **USER2** (`JtagDiag` sits on
USER3):

```
host -> target, 256-bit DR, LSB first:
    bits[7:0]     command: 0x01 = consume one TX byte; 0xB0 = burst push
    bits[15:8]    burst length, 0..30
    bits[255:16]  burst data
target -> host, 32-bit capture:
    [31:24] magic 0xC, [9] rx_busy, [8] byte_ready, [7:0] byte
```

A 32-bit scan costs ~0.86 ms, far too slow to move tens of megabytes a byte at a
time; a 256-bit scan costs only ~0.67 ms, so the downlink carries 30 bytes per
transaction. Overall throughput measured ~23 KiB/s.

Traps hit on the way:

- **Select the USER instruction once**: resetting the TAP before every scan
  corrupts the data.
- **Commands must be shifted as the full 256-bit word**, otherwise the host bits
  land in the upper half and the device never decodes the command.
- A zero-length burst used to wedge the console permanently (the drain counter
  only cleared at `len == 1`); `litex/xc7k325t_linux.py` fixes it with
  `busy.eq(burst_len_j != 0)`.

Usage:

```bash
python scripts/litex_jtag_console.py --timeout 20        # read for 20 s
python scripts/litex_jtag_console.py --send "help\n" --timeout 10
python scripts/litex_jtag_console.py --interactive
```

If the status word's magic is not 0xC the bitstream is wrong or not loaded. The
bridge is `xvcd-ch347.service` (a user unit on `127.0.0.1:2542`).

## 5. Getting the image onto the board

### 5.1 Boot from QSPI (normal path)

The payload is stored in the onboard MT25QL128 (16 MB) and the BIOS copies it into
DDR with `flashboot`. The image layout at flash offset 0 is `u32 length`,
`u32 crc32`, then the payload; `check_image_in_flash()` validates it.

```bash
# write the image (the FPGA must be configured first)
openFPGALoader -c ch347_jtag -f --fpga-part xc7k325tffg676 \
    --file-type bin --offset 0 build/linux/flashimg.bin
```

The QSPI pins come from the core-board schematic: CS# C23, D0 B24, D1 A25,
D2 B22, D3 A22, with CCLK driven through STARTUPE2. The flash is memory-mapped at
`0x01000000` and `FLASH_BOOT_ADDRESS` is set to that address.

Note that the 16 MB flash cannot hold both the ~11.4 MB bitstream and an ~11 MB
payload; the bitstream is therefore configured over JTAG (~26 s) and only the
payload lives in flash.

### 5.2 Serial boot over JTAG (fallback)

The BIOS serial-boot protocol (from LiteX) uses the same console:

| Command | Value | Meaning |
| --- | --- | --- |
| `SFL_CMD_ABORT` | 0x00 | end the session, back to the console |
| `SFL_CMD_LOAD` | 0x01 | write frame with address + data (CRC16), answered with `K` |
| `SFL_CMD_JUMP` | 0x02 | jump to an address |

- Frames are 251 bytes (byte-identical to `litex_term`'s `SFLFrame`, verified).
- **One session accepts about 1.2 MB (≈90 s)** before the device reports a frame
  timeout, deterministically. Large images must be split, one session per chunk,
  closed with `ABORT`.
- `scripts/litex_sfl_resume_boot.py` adds resume: it remembers the last confirmed
  offset, aborts on failure, re-enters serial boot and continues from there,
  counting `restarts`.

`build/linux/fw_payload.bin` is a native OpenSBI fw_payload (not a hand-made
concatenation):

```
0x40000000  fw_jump (535,008 B, includes OpenSBI's own FDT)
0x40400000  Linux Image
```

## 6. Things that bit us (all fixed)

### 6.1 The DTB address

OpenSBI's generic platform answers `fw_next_arg1` with `_fw_start +
FW_PAYLOAD_FDT_OFFSET`, and the default offset is `FW_JUMP_FDT_OFFSET` (0x2200000),
i.e. a1 = 0x42200000 — an address the payload never wrote. Passing
`FW_PAYLOAD_FDT_OFFSET=0x3f020` points a1 at the DTB that OpenSBI already carries
at 0x4003f020, so no separate DTB load is needed.

### 6.2 SBI PMU illegal instruction

The `riscv-pmu-sbi` driver writes a CSR this core does not implement and panics
during CPU hotplug bring-up. `CONFIG_RISCV_PMU_SBI` is disabled while
`CONFIG_RISCV_PMU` / `RISCV_PMU_LEGACY` stay enabled.

### 6.3 64-bit kernel on a 32-bit hart

A tree configured with `CONFIG_64BIT` / `ARCH_RV64I` produces an image whose
`text_offset` is 0x200000 and which traps immediately on this RV32 core — the
symptom is a completely silent boot after the OpenSBI banner. `rv32_defconfig`
plus the options listed in `docs/status.md` fixes it; the resulting image has
`text_offset = 0x400000`, which matches `FW_PAYLOAD_OFFSET`.

### 6.4 initramfs

An external initrd failed with `Initramfs unpacking failed: invalid magic`. The
rootfs is now built into the kernel (`CONFIG_INITRAMFS_SOURCE`), so nothing extra
has to be loaded at boot.

### 6.5 Bandwidth

At ~23 KiB/s a 34 MB image costs ~24 minutes, which is why the payload is trimmed
(`docs/status.md`) and, ultimately, why it moved into flash.

## 7. Logs and scripts

| Path | Purpose |
| --- | --- |
| `scripts/litex_jtag_console.py` | XVC + JTAG console client (read/write, bursts) |
| `scripts/litex_sfl_upload.py` | chunked SFL upload (one session per chunk) |
| `scripts/litex_sfl_resume_boot.py` | resume-aware upload + final JUMP + follow |
| `scripts/litex_sfl_chunk_boot.py` | earlier fixed-chunk variant |
| `scripts/litex_boot_payload.py` | serial-boot session helper (enter/exit/follow) |
| `scripts/litex_ddr_stream.py` | DDR read/write streaming (early DDR validation) |
| `scripts/build_litex_flash.tcl` | Vivado batch flow for the current bitstream |
| `build/litex/litex.log` | gateware generation log |
| `/tmp/kbuild*.log` | kernel build logs |
| `/tmp/boot_*.log` | captured boot logs |
