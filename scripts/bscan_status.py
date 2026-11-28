#!/usr/bin/env python3
"""Read the DDR3 bring-up status register over the XVC cable.

The design exposes a 32-bit status word on JTAG USER1 (IR 0x02) through a
BSCANE2 primitive, so no Vivado hardware manager / ILA licence is involved:

   [0]     init_calib_complete
   [1]     error_flag            (vendor R/W mismatch)
   [2]     test_led              (vendor pass indicator, toggles on success)
   [3]     mmcm_locked
   [4]     ui_clk_sync_rst
   [5]     app_rdy
   [6]     app_wdf_rdy
   [7]     0
   [9:8]   rw state              (0 idle, 1 write, 2 wait, 3 read)
   [17:10] rd_cnt[7:0]           (low byte of the expected read value)
   [25:18] wr_addr_cnt[7:0]
   [27:26] 0
   [31:28] magic = 0x1

usage: bscan_status.py [host] [port] [--loop N] [--delay S]
"""
import socket
import struct
import sys
import time

HOST = "127.0.0.1"
PORT = 2542
LOOP = 1
DELAY = 1.0

args = sys.argv[1:]
pos = []
i = 0
while i < len(args):
    a = args[i]
    if a == "--loop":
        i += 1
        LOOP = int(args[i])
    elif a == "--delay":
        i += 1
        DELAY = float(args[i])
    else:
        pos.append(a)
    i += 1
if len(pos) >= 1:
    HOST = pos[0]
if len(pos) >= 2:
    PORT = int(pos[1])

USER1 = 0x02


class XVC:
    def __init__(self, host, port):
        self.s = socket.create_connection((host, port), timeout=15)
        self.s.sendall(b"getinfo:")
        self.info = self._rx(20).decode(errors="replace").strip()

    def _rx(self, n):
        buf = b""
        while len(buf) < n:
            c = self.s.recv(n - len(buf))
            if not c:
                raise RuntimeError("connection closed")
            buf += c
        return buf

    def shift(self, tms, tdi):
        n = len(tms)
        nb = (n + 7) // 8
        pkt = b"shift:" + struct.pack("<I", n)
        for arr in (tms, tdi):
            b = bytearray(nb)
            for k, v in enumerate(arr):
                if v:
                    b[k // 8] |= 1 << (k % 8)
            pkt += bytes(b)
        self.s.sendall(pkt)
        raw = self._rx(nb)
        return [(raw[k // 8] >> (k % 8)) & 1 for k in range(n)]

    def reset(self):
        self.shift([1] * 6, [0] * 6)     # -> Test-Logic-Reset
        self.shift([0], [0])             # -> Run-Test/Idle

    def shift_ir(self, value, nbits=6):
        tms = [1, 1, 0, 0] + [0] * (nbits - 1) + [1] + [1, 0]
        tdi = [0, 0, 0, 0] + [(value >> k) & 1 for k in range(nbits)] + [0, 0, 0]
        return self.shift(tms, tdi)[4:4 + nbits]

    def shift_dr(self, value, nbits):
        tms = [1, 0, 0] + [0] * (nbits - 1) + [1] + [1, 0]
        tdi = [0, 0, 0] + [(value >> k) & 1 for k in range(nbits)] + [0, 0]
        return self.shift(tms, tdi)[3:3 + nbits]

    @staticmethod
    def pack(bits):
        return sum(b << k for k, b in enumerate(bits))


def read_status(j):
    j.reset()
    j.shift_ir(USER1)
    return j.pack(j.shift_dr(0, 32))


def main():
    j = XVC(HOST, PORT)
    print("bridge : %s -> %s:%d" % (j.info, HOST, PORT))
    for n in range(LOOP):
        w = read_status(j)
        magic = (w >> 28) & 0xF
        print("\n--- sample %d, raw 0x%08X (magic 0x%X) ---" % (n + 1, w, magic))
        if magic != 0x1:
            print("  !! magic mismatch - USER1 register not responding")
        temp_raw = (w >> 10) & 0xFFF
        temp_c = temp_raw * 503.975 / 4096.0 - 273.15
        print("  init_calib_complete : %d" % (w & 1))
        print("  error_flag          : %d" % ((w >> 1) & 1))
        print("  test_led            : %d" % ((w >> 2) & 1))
        print("  mmcm_locked         : %d   (50 -> 500 MHz MMCM)" % ((w >> 3) & 1))
        print("  ui_clk_sync_rst     : %d" % ((w >> 4) & 1))
        print("  app_rdy             : %d" % ((w >> 5) & 1))
        print("  app_wdf_rdy         : %d" % ((w >> 6) & 1))
        print("  rw state            : %d" % ((w >> 8) & 3))
        print("  device_temp         : raw %4d -> %.1f C" % (temp_raw, temp_c))
        print("  rd_cnt[3:0]         : 0x%X" % ((w >> 22) & 0xF))
        if n + 1 < LOOP:
            time.sleep(DELAY)
    j.s.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
