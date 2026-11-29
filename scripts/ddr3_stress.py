#!/usr/bin/env python3
"""DDR3 soak test: measure achieved bandwidth and check for read/write errors.

The bring-up design exposes four 32-bit JTAG data registers through BSCANE2, so
the whole test runs over the same XVC cable without Vivado:

    USER1 (IR 0x02)  status word   (init_calib_complete, error_flag, state, temp)
    USER2 (IR 0x03)  accepted write commands  (32 B each)
    USER3 (IR 0x04)  returned read beats      (32 B each)
    USER4 (IR 0x05)  free running ui_clk cycles

The 32-bit cycle counter wraps every 2**32 / F_UI seconds (~34 s at 125 MHz), so
keep the sampling interval well below half of that - the default is 10 s.

The counters only run after calibration, so bandwidth follows from two samples:

    write BW = d(wr) * 32 B / (d(cycles) / F_UI)
    read  BW = d(rd) * 32 B / (d(cycles) / F_UI)

usage:
    python scripts/ddr3_stress.py [host] [port] [--minutes 10] [--interval 30]
                                  [--f-ui 125e6]

exit code 0 only if calibration stayed up, no read/write error appeared and the
counters kept moving.
"""
import socket
import struct
import sys
import time

HOST = "127.0.0.1"
PORT = 2542
MINUTES = 10.0
INTERVAL = 10.0
F_UI = 125e6          # ui_clk = PHY 500 MHz / 4:1

USER1 = 0x02   # the only JTAG data register; the low 2 TDI bits select the value
SEL_STATUS, SEL_WR, SEL_RD, SEL_CYC = 0, 1, 2, 3

BYTES_PER_BEAT = 32   # 256-bit app data width
PASS_BEATS = 1 << 25  # vendor TEST_LENGTH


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
        self.shift([1] * 6, [0] * 6)
        self.shift([0], [0])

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

    def read_sel(self, sel):
        """Select a value, then read it.

        The selector is latched on Update-DR, and CAPTURE of the *next* DR access
        picks it up, so one read costs two DR shifts.
        """
        self.reset()
        self.shift_ir(USER1)
        self.shift_dr(sel, 32)          # latches reg_sel
        return self.pack(self.shift_dr(sel, 32))


def fmt_bw(bytes_per_s):
    if bytes_per_s >= 1e9:
        return "%.2f GB/s" % (bytes_per_s / 1e9)
    return "%.0f MB/s" % (bytes_per_s / 1e6)


def main():
    global HOST, PORT, MINUTES, INTERVAL, F_UI
    args = sys.argv[1:]
    pos = []
    i = 0
    while i < len(args):
        a = args[i]
        if a in ("--minutes", "--interval", "--f-ui"):
            i += 1
            v = float(args[i])
            if a == "--minutes":
                MINUTES = v
            elif a == "--interval":
                INTERVAL = v
            else:
                F_UI = v
        else:
            pos.append(a)
        i += 1
    if len(pos) >= 1:
        HOST = pos[0]
    if len(pos) >= 2:
        PORT = int(pos[1])

    j = XVC(HOST, PORT)
    print("bridge   : %s" % j.info)
    print("plan     : %.1f min soak, sample every %.0f s, F_UI = %.1f MHz"
          % (MINUTES, INTERVAL, F_UI / 1e6))
    print("")

    d0 = {"wr": j.read_sel(SEL_WR), "rd": j.read_sel(SEL_RD), "cyc": j.read_sel(SEL_CYC)}
    t0 = time.time()
    first = d0

    header = ("  %-8s %-10s %-10s %-9s %-9s %-8s %-7s"
              % ("elapsed", "wr BW", "rd BW", "passes", "temp", "calib", "err"))
    print(header)
    print("  " + "-" * (len(header) - 2))

    failures = []
    sum_wr = sum_rd = sum_cyc = 0
    prev = dict(d0)
    t_prev = t0
    last = d0

    while time.time() - t0 < MINUTES * 60:
        time.sleep(min(INTERVAL, max(1.0, MINUTES * 60 - (time.time() - t0))))
        st = j.read_sel(SEL_STATUS)
        cur = {"wr": j.read_sel(SEL_WR), "rd": j.read_sel(SEL_RD), "cyc": j.read_sel(SEL_CYC)}
        now = time.time()

        magic = (st >> 28) & 0xF
        calib = st & 1
        err = (st >> 1) & 1
        temp_raw = (st >> 10) & 0xFFF
        temp_c = temp_raw * 503.975 / 4096.0 - 273.15

        if magic != 0x1:
            failures.append("status register stopped responding (magic 0x%X)" % magic)
            break
        if calib != 1:
            failures.append("init_calib_complete dropped to 0")
            break
        if err:
            failures.append("error_flag set - DDR3 read/write mismatch")
            break

        d_cyc = (cur["cyc"] - prev["cyc"]) & 0xFFFFFFFF
        d_wr = (cur["wr"] - prev["wr"]) & 0xFFFFFFFF
        d_rd = (cur["rd"] - prev["rd"]) & 0xFFFFFFFF
        if d_cyc == 0:
            failures.append("ui_clk cycle counter stopped")
            break
        if d_cyc >= 0x80000000:
            failures.append("sampling interval too long for the 32-bit cycle counter "
                            "(%d cycles) - rerun with --interval <= 15" % d_cyc)
            break

        dt = d_cyc / F_UI
        wr_bw = d_wr * BYTES_PER_BEAT / dt
        rd_bw = d_rd * BYTES_PER_BEAT / dt
        total_beats = (cur["rd"] - first["rd"]) & 0xFFFFFFFF

        print("  %-8s %-10s %-10s %-9d %-9s %-8s %-7s"
              % ("%.0fs" % (now - t0), fmt_bw(wr_bw), fmt_bw(rd_bw),
                 total_beats // PASS_BEATS, "%.1fC" % temp_c, "ok", "ok"))

        sum_wr += d_wr
        sum_rd += d_rd
        sum_cyc += d_cyc

        prev = cur
        t_prev = now
        last = cur

    # ------------------------------------------------------------------ summary
    d_cyc, d_wr, d_rd = sum_cyc, sum_wr, sum_rd
    elapsed = d_cyc / F_UI

    print("")
    if elapsed > 0:
        print("  total data  : write %.2f GB, read %.2f GB"
              % (d_wr * BYTES_PER_BEAT / 1e9, d_rd * BYTES_PER_BEAT / 1e9))
        print("  average BW  : write %s, read %s"
              % (fmt_bw(d_wr * BYTES_PER_BEAT / elapsed),
                 fmt_bw(d_rd * BYTES_PER_BEAT / elapsed)))
        print("  passes      : %d write+read cycles of %d beats (256 MB each way)"
              % (d_rd // PASS_BEATS, PASS_BEATS))
    print("  wall / FPGA : %.1f s / %.1f s" % (time.time() - t0, elapsed))

    if failures:
        for f in failures:
            print("  FAIL: %s" % f)
        return 1
    if d_cyc == 0:
        print("  FAIL: no activity - counters never advanced")
        return 1
    print("  PASS: calibration held, no read/write errors, counters running")
    return 0


if __name__ == "__main__":
    sys.exit(main())
