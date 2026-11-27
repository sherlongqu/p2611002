#!/usr/bin/env bash
# Build OpenSBI + Linux Kernel + Minimal BusyBox Initramfs for RISC-V (RV32IMA)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK_DIR="$ROOT_DIR/build/linux"
CROSS_COMPILE="${CROSS_COMPILE:-riscv64-linux-gnu-}"
ARCH="riscv"

mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

echo "[1/4] Checking host tools..."
for cmd in git make "${CROSS_COMPILE}gcc" dtc; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "Missing required tool: $cmd"
        echo "Install on Debian/RPi OS: sudo apt install -y gcc-riscv64-linux-gnu device-tree-compiler bc bison flex libssl-dev"
        exit 1
    fi
done

echo "[2/4] Compiling Device Tree Blob (xc7k325t.dtb)..."
dtc -I dts -O dtb -o "$WORK_DIR/xc7k325t.dtb" "$ROOT_DIR/dts/xc7k325t_riscv_linux.dts"

echo "[3/4] Fetching & building OpenSBI (generic platform, RV32)..."
if [ ! -d "$WORK_DIR/opensbi" ]; then
    git clone --depth 1 https://github.com/riscv-software-src/opensbi.git "$WORK_DIR/opensbi"
fi
make -C "$WORK_DIR/opensbi" \
    CROSS_COMPILE="$CROSS_COMPILE" \
    PLATFORM=generic \
    PLATFORM_RISCV_XLEN=32 \
    PLATFORM_RISCV_ISA=rv32ima \
    FW_FDT_PATH="$WORK_DIR/xc7k325t.dtb" \
    -j"$(nproc)"

echo "[4/4] Ready! OpenSBI firmware built at:"
ls -lh "$WORK_DIR/opensbi/build/platform/generic/firmware/fw_jump.bin"
echo "Next: Build Linux Image with ARCH=riscv CROSS_COMPILE=$CROSS_COMPILE rv32_defconfig"
