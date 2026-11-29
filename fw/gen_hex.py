#!/usr/bin/env python3
"""Generate minimal RV32I firmware.hex without requiring riscv64-unknown-elf-gcc.

The stub prints a banner, waits (bounded) for DDR3 calibration and then writes
and reads back one word through the SoC's DDR3 bridge, so the JTAG console shows
whether the SoC datapath to the MIG works.  (The UART bytes are captured by
rtl/jtag_uart.v, so no UART wire is needed.)

Console output:
    RV32I OK
    D     DDR3 calibrated (0x1000_0020 bit 0 set)
    d     DDR3 did not calibrate before the timeout
    W     write/read through the DDR3 bridge matched
    w     write/read mismatch

Encoding is done by hand because the lab host has no RISC-V toolchain; labels are
resolved in a second pass so the branch offsets stay correct.
"""

# --------------------------------------------------------------- instruction encoders
def lui(rd, imm20):
    return ((imm20 & 0xFFFFF) << 12) | (rd << 7) | 0x37

def addi(rd, rs1, imm12):
    return ((imm12 & 0xFFF) << 20) | (rs1 << 15) | (0 << 12) | (rd << 7) | 0x13

def andi(rd, rs1, imm12):
    return ((imm12 & 0xFFF) << 20) | (rs1 << 15) | (7 << 12) | (rd << 7) | 0x13

def lw(rd, rs1, imm12):
    return ((imm12 & 0xFFF) << 20) | (rs1 << 15) | (2 << 12) | (rd << 7) | 0x03

def sw(rs2, rs1, imm12):
    imm = imm12 & 0xFFF
    return ((imm >> 5) << 25) | (rs2 << 20) | (rs1 << 15) | (2 << 12) | ((imm & 0x1F) << 7) | 0x23

def bne(rs1, rs2, offset):
    imm = offset & 0x1FFF
    return (((imm >> 12) & 1) << 31) | (((imm >> 5) & 0x3F) << 25) | (rs2 << 20) | \
           (rs1 << 15) | (1 << 12) | (((imm >> 1) & 0xF) << 8) | (((imm >> 11) & 1) << 7) | 0x63

def jal(rd, offset):
    imm = offset & 0x1FFFFF
    return (((imm >> 20) & 1) << 31) | (((imm >> 1) & 0x3FF) << 21) | (((imm >> 11) & 1) << 20) | \
           (((imm >> 12) & 0xFF) << 12) | (rd << 7) | 0x6F


# ------------------------------------------------------------------- tiny assembler
words = []
labels = {}
fixups = []          # (word index, label, kind, operands)


def label(name):
    labels[name] = len(words)


def emit(word):
    words.append(word)
    return len(words) - 1


def bne_lbl(rs1, rs2, target):
    fixups.append((emit(0), target, "bne", (rs1, rs2)))


def jal_lbl(rd, target):
    fixups.append((emit(0), target, "jal", (rd,)))


def print_char(ch):
    """Busy-wait on UART_STATUS then write the byte: 5 instructions, 20 bytes."""
    emit(lw(2, 1, 4))                   # x2 = UART_STATUS
    emit(andi(2, 2, 1))                 # tx_busy?
    emit(bne(2, 0, -8))                 # spin while busy (back to the lw)
    emit(addi(2, 0, ord(ch)))
    emit(sw(2, 1, 0))                   # UART_DATA = ch


def print_str(s):
    for ch in s:
        print_char(ch)


# ------------------------------------------------------------------------ the program
emit(lui(1, 0x10000))                   # x1 = 0x1000_0000 (MMIO base)
print_str("RV32I OK\r\n")

# bounded wait for DDR3 calibration: 2M iterations is plenty at 50 MHz
emit(lui(4, 0x00200))                   # x4 = 0x0020_0000
label("wait")
emit(lw(2, 1, 0x20))                    # x2 = DDR3_STATUS
emit(andi(2, 2, 1))
bne_lbl(2, 0, "calib_ok")
emit(addi(4, 4, -1))
bne_lbl(4, 0, "wait")
print_str("d\r\n")
jal_lbl(0, "prompt")

label("calib_ok")
print_str("D\r\n")

# write 0x1234_5678 to DDR3 base and read it back
emit(lui(6, 0x80000))                   # x6 = 0x8000_0000
emit(lui(5, 0x12345))
emit(addi(5, 5, 0x678))                 # x5 = 0x1234_5678
emit(sw(5, 6, 0))
emit(lw(7, 6, 0))
bne_lbl(5, 7, "mismatch")
print_str("W\r\n")
jal_lbl(0, "prompt")

label("mismatch")
print_str("w\r\n")

# ------------------------------------------------------------------ interactive
# Poll UART_DATA; every received byte is echoed back, and a carriage return also
# prints a fresh prompt.  Bytes arrive from the JTAG console (rtl/jtag_uart.v)
# through the same MMIO register as a real UART would use.
label("prompt")
print_str("\r\n> ")

label("loop")
emit(lw(2, 1, 0))                       # x2 = UART_DATA  ([8] = rx_valid)
emit(andi(3, 2, 0x100))                 # rx_valid?
bne_lbl(3, 0, "got")
jal_lbl(0, "loop")

label("got")
emit(andi(2, 2, 0xFF))                  # x2 = received byte
emit(lw(4, 1, 4))                       # x4 = UART_STATUS
emit(andi(4, 4, 1))                     # tx_busy?
emit(bne(4, 0, -8))                     # spin while busy
emit(sw(2, 1, 0))                       # echo the byte
emit(addi(5, 0, 13))                    # x5 = '\r'
bne_lbl(2, 5, "loop")                   # not a newline -> keep polling
jal_lbl(0, "prompt")

# ------------------------------------------------------------------- resolve labels
for idx, target, kind, ops in fixups:
    offset = labels[target] * 4 - idx * 4
    if kind == "bne":
        words[idx] = bne(ops[0], ops[1], offset)
    else:
        words[idx] = jal(ops[0], offset)

with open("fw/firmware.hex", "w") as f:
    for w in words:
        f.write(f"{w:08x}\n")
print(f"Generated fw/firmware.hex ({len(words)} words, {len(words) * 4} bytes)")
