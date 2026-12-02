#!/bin/bash
# Build a 32-bit (rv32ima, soft-float) RISC-V userland for the LiteX SoC and
# install BusyBox into build/linux/rootfs.
#
# Debian's riscv64-linux-gnu toolchain only ships lp64d libc, so this script
# builds musl for riscv32 and borrows an rv32 soft-float libgcc from the
# bare-metal riscv64-unknown-elf toolchain (its rv32ia/ilp32 multilib contains
# no compressed instructions, which matters because the VexRiscv core has no C
# extension).
#
# Prerequisites (both already on the Pi):
#   - riscv64-linux-gnu-gcc   (assembler/compiler/ld)
#   - riscv64-unknown-elf-gcc (libgcc for rv32ia/ilp32)
#
# Usage: ./scripts/build_rv32_userspace.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PREFIX="${PREFIX:-$HOME/rv32musl}"
MUSL_VER="${MUSL_VER:-1.2.5}"
WORK="${WORK:-/tmp}"
ARCH_FLAGS="-march=rv32ima_zicsr_zifencei -mabi=ilp32"

echo "[1/5] musl $MUSL_VER -> $PREFIX"
if [ ! -d "$WORK/musl-$MUSL_VER" ]; then
    curl -fL -o "$WORK/musl.tar.gz" "https://musl.libc.org/releases/musl-$MUSL_VER.tar.gz"
    tar xzf "$WORK/musl.tar.gz" -C "$WORK"
fi
cd "$WORK/musl-$MUSL_VER"
./configure --target=riscv32-linux-musl --prefix="$PREFIX" --disable-shared \
    CROSS_COMPILE=riscv64-linux-gnu- CFLAGS="$ARCH_FLAGS -O2"
make -j"$(nproc)"
make install

echo "[2/5] borrowing rv32 soft-float libgcc from riscv64-unknown-elf"
LIBGCC="$(riscv64-unknown-elf-gcc $ARCH_FLAGS -print-libgcc-file-name)"
cp "$LIBGCC" "$PREFIX/lib/libgcc.a"
mkdir -p "$PREFIX/lib"
for l in libcrypt libm libresolv librt; do
    [ -f "$PREFIX/lib/$l.a" ] || riscv64-linux-gnu-ar rc "$PREFIX/lib/$l.a"
done

echo "[3/5] writing the rv32cc wrapper"
cat > "$PREFIX/bin/rv32cc" <<WRAP
#!/bin/sh
# rv32ima/ilp32 musl wrapper. musl-gcc's own specs replace the driver's *link
# spec, which drops the -melf32lriscv selection, so we do it by hand: compile
# steps pass straight through, link steps get musl's crt objects and the rv32
# libgcc, and -nostdlib keeps the driver from pulling in its lp64d crt files.
R="riscv64-linux-gnu-gcc"
INC="-nostdinc -isystem $PREFIX/include -idirafter /usr/riscv64-linux-gnu/include"
ARCH="$ARCH_FLAGS"
for a in "\$@"; do
    case "\$a" in
        -c|-S|-E|-r) exec \$R \$INC \$ARCH "\$@" ;;
    esac
done
exec \$R \$INC \$ARCH -nostdlib -static -Wl,-melf32lriscv \\
    $PREFIX/lib/crt1.o $PREFIX/lib/crti.o \\
    "\$@" -L$PREFIX/lib -lc -lgcc $PREFIX/lib/crtn.o
WRAP
chmod +x "$PREFIX/bin/rv32cc"

echo "[4/5] building BusyBox (static, rv32)"
cd "$ROOT/build/linux/busybox"
make clean >/dev/null 2>&1 || true
sed -i 's/^CONFIG_HWCLOCK=y/# CONFIG_HWCLOCK is not set/' .config   # no SYS_settimeofday on riscv32
make ARCH=riscv CROSS_COMPILE=riscv64-linux-gnu- CC="$PREFIX/bin/rv32cc" \
    HOSTCC=gcc -j"$(nproc)"

echo "[5/5] installing into build/linux/rootfs"
make ARCH=riscv CROSS_COMPILE=riscv64-linux-gnu- CC="$PREFIX/bin/rv32cc" \
    HOSTCC=gcc CONFIG_PREFIX="$ROOT/build/linux/rootfs" install
cat > "$ROOT/build/linux/rootfs/init" <<'INIT'
#!/bin/sh
export PATH=/sbin:/usr/sbin:/bin:/usr/bin
mount -t devtmpfs none /dev
mount -t proc none /proc
mount -t sysfs none /sys
exec </dev/console >/dev/console 2>&1
echo ""
echo "=========================================="
echo "  XC7K325T RV32 Linux - BusyBox shell"
echo "=========================================="
uname -a
exec sh
INIT
chmod 755 "$ROOT/build/linux/rootfs/init"

file "$ROOT/build/linux/rootfs/bin/busybox"
echo "done - now rebuild the kernel Image and the fw_payload"
