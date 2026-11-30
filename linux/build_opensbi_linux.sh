#!/usr/bin/env bash
# End-to-End RISC-V Linux Build Script (DTB + OpenSBI + Linux Kernel + BusyBox Initramfs)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
WORK_DIR="$ROOT_DIR/build/linux"
CROSS_COMPILE="${CROSS_COMPILE:-riscv64-linux-gnu-}"
ARCH="riscv"
JOBS="$(nproc)"

mkdir -p "$WORK_DIR"
cd "$WORK_DIR"

echo "[1/5] Checking host build tools..."
for cmd in git make "${CROSS_COMPILE}gcc" dtc cpio gzip; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "Missing required tool: $cmd"
        echo "Install: sudo apt install -y gcc-riscv64-linux-gnu device-tree-compiler bc bison flex libssl-dev cpio"
        exit 1
    fi
done

echo "[2/5] Compiling Device Tree Blob (rv32.dtb)..."
DTS_SRC="$ROOT_DIR/build/litex/rv32.dts"
if [ ! -s "$DTS_SRC" ]; then
    DTS_SRC="$ROOT_DIR/dts/xc7k325t_riscv_linux.dts"
    echo "Using fallback DTS: $DTS_SRC (run litex/xc7k325t_linux.py to generate LiteX-matched rv32.dts)"
fi
dtc -I dts -O dtb -o "$WORK_DIR/rv32.dtb" "$DTS_SRC"

echo "[3/5] Building OpenSBI (generic RV32IMA)..."
if [ ! -d "$WORK_DIR/opensbi" ]; then
    git clone --depth 1 https://github.com/riscv-software-src/opensbi.git "$WORK_DIR/opensbi"
fi
make -C "$WORK_DIR/opensbi" \
    CROSS_COMPILE="$CROSS_COMPILE" \
    PLATFORM=generic \
    PLATFORM_RISCV_XLEN=32 \
    PLATFORM_RISCV_ISA=rv32imazicsr_zifencei \
    FW_FDT_PATH="$WORK_DIR/rv32.dtb" \
    -j"$JOBS"
cp "$WORK_DIR/opensbi/build/platform/generic/firmware/fw_jump.bin" "$WORK_DIR/opensbi.bin"

echo "[4/5] Building Linux Kernel (rv32_defconfig + LiteUART + Initramfs)..."
if [ ! -d "$WORK_DIR/linux" ]; then
    git clone --depth 1 --branch v6.6 https://github.com/torvalds/linux.git "$WORK_DIR/linux"
fi
make -C "$WORK_DIR/linux" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" rv32_defconfig
"$WORK_DIR/linux/scripts/config" --file "$WORK_DIR/linux/.config" \
    --enable BLK_DEV_INITRD \
    --enable SERIAL_LITEUART \
    --enable SERIAL_LITEUART_CONSOLE \
    --enable SERIAL_8250 \
    --enable SERIAL_8250_CONSOLE
make -C "$WORK_DIR/linux" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" olddefconfig
make -C "$WORK_DIR/linux" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" Image -j"$JOBS"
cp "$WORK_DIR/linux/arch/riscv/boot/Image" "$WORK_DIR/Image"

echo "[5/5] Building BusyBox minimal initramfs (rootfs.cpio.gz)..."
if [ ! -d "$WORK_DIR/busybox" ]; then
    git clone --depth 1 --branch 1_36_stable https://git.busybox.net/busybox "$WORK_DIR/busybox"
fi
make -C "$WORK_DIR/busybox" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" defconfig
sed -i 's/# CONFIG_STATIC is not set/CONFIG_STATIC=y/' "$WORK_DIR/busybox/.config"
sed -i 's/CONFIG_TC=y/# CONFIG_TC is not set/' "$WORK_DIR/busybox/.config"
make -C "$WORK_DIR/busybox" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" -j"$JOBS"
make -C "$WORK_DIR/busybox" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" CONFIG_PREFIX="$WORK_DIR/rootfs" install

mkdir -p "$WORK_DIR/rootfs"/{proc,sys,dev,etc,tmp}
cat > "$WORK_DIR/rootfs/init" << 'INIT_EOF'
#!/bin/sh
mount -t proc none /proc
mount -t sysfs none /sys
mount -t devtmpfs none /dev || true
echo ""
echo "========================================"
echo "  XC7K325T RISC-V Linux Booted!"
echo "========================================"
exec /bin/sh
INIT_EOF
chmod +x "$WORK_DIR/rootfs/init"
(cd "$WORK_DIR/rootfs" && find . | cpio -o -H newc | gzip > "$WORK_DIR/rootfs.cpio.gz")

cat > "$WORK_DIR/boot.json" << 'BOOT_EOF'
{
    "Image":        "0x40000000",
    "rv32.dtb":     "0x40ef0000",
    "rootfs.cpio.gz": "0x41000000",
    "opensbi.bin":  "0x40f00000"
}
BOOT_EOF

echo "Done! Artifacts in $WORK_DIR:"
ls -lh "$WORK_DIR/opensbi.bin" "$WORK_DIR/Image" "$WORK_DIR/rv32.dtb" "$WORK_DIR/rootfs.cpio.gz" "$WORK_DIR/boot.json"
