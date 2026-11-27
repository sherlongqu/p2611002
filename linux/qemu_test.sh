#!/usr/bin/env bash
# Quick QEMU boot test for RISC-V Linux kernel & initramfs
set -euo pipefail

WORK_DIR="$(cd "$(dirname "$0")/.." && pwd)/build/linux"
KERNEL="${1:-$WORK_DIR/Image}"
INITRD="${2:-$WORK_DIR/rootfs.cpio.gz}"

if ! command -v qemu-system-riscv32 >/dev/null 2>&1; then
    echo "Install QEMU: sudo apt install -y qemu-system-misc"
    exit 1
fi

qemu-system-riscv32 \
    -M virt \
    -m 1024M \
    -nographic \
    -bios default \
    -kernel "$KERNEL" \
    -initrd "$INITRD" \
    -append "console=ttyS0 earlycon=sbi root=/dev/ram0 rw init=/init"
