#!/usr/bin/env python3
"""Generate minimal RV32I firmware.hex without requiring riscv64-unknown-elf-gcc."""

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
    return (((imm >> 12) & 1) << 31) | (((imm >> 5) & 0x3F) << 25) | (rs2 << 20) | (rs1 << 15) | (1 << 12) | (((imm >> 1) & 0xF) << 8) | (((imm >> 11) & 1) << 7) | 0x63

def jal(rd, offset):
    imm = offset & 0x1FFFFF
    return (((imm >> 20) & 1) << 31) | (((imm >> 1) & 0x3FF) << 21) | (((imm >> 11) & 1) << 20) | (((imm >> 12) & 0xFF) << 12) | (rd << 7) | 0x6F

words = [lui(1, 0x10000)]  # x1 = 0x1000_0000 (MMIO base)
for ch in "RV32I OK\r\n":
    words.append(lw(2, 1, 4))       # x2 = UART_STATUS
    words.append(andi(2, 2, 1))     # tx_busy?
    words.append(bne(2, 0, -8))     # spin while busy
    words.append(addi(2, 0, ord(ch)))
    words.append(sw(2, 1, 0))       # UART_DATA = ch

words.append(addi(3, 0, 0xA))       # LED pattern 4'b1010
words.append(sw(3, 1, 16))          # GPIO_LED = 0xA
words.append(jal(0, 0))             # halt loop

with open("fw/firmware.hex", "w") as f:
    for w in words:
        f.write(f"{w:08x}\n")
print(f"Generated fw/firmware.hex ({len(words)} words)")
