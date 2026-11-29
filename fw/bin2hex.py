#!/usr/bin/env python3
"""Convert firmware.bin into the one-32-bit-word-per-line hex the BRAM expects."""

data = open("firmware.bin", "rb").read()
data += b"\x00" * ((4 - len(data) % 4) % 4)

with open("firmware.hex", "w") as f:
    for i in range(0, len(data), 4):
        f.write("%08x\n" % int.from_bytes(data[i:i + 4], "little"))

print("firmware.hex: %d words (%d bytes)" % (len(data) // 4, len(data)))
