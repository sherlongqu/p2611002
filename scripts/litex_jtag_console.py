#!/usr/bin/env python3
"""Console for the LiteX SoC on this board.

LiteX's JTAGPHY transmit path never releases a byte on this design (the UART TX
FIFO ends up with valid=1 while the PHY side never pops), so the SoC carries a
small replacement (`JtagConsole` in litex/xc7k325t_linux.py) that taps the UART
streams with proper backpressure and exposes one byte at a time on a private JTAG
chain (USER2).

Protocol:

    status word (low 32 bits of a DR scan, LSB first):
        [31:24] magic 0xC, [9] rx_busy, [8] byte_ready, [7:0] byte
    256-bit commands:
        bits[7:0]  = 0x01  consume one byte
        bits[7:0]  = 0xB0  burst push, length in bits[15:8], data from bits[16]

Two hard-won rules:
  * select USER once and keep it: resetting the TAP between scans corrupts data.
  * commands must be shifted as the full 256-bit word, otherwise the host bits
    land in the upper half and the command is never decoded.

The CH347 XVC daemon wedges now and then; every transaction has a short timeout
and a stall raises XVCStalled so callers can drop the transfer and reconnect.
"""
import os
import socket
import struct
import sys
import threading
import time

HOST_PORT = ("127.0.0.1", 2542)
USER = 0x03           # chain 2: the JtagConsole
MAGIC = 0xC
BURST_MAX = 30


class XVCStalled(Exception):
    """The daemon stopped answering; the link has been reset."""


class XVC:
    def __init__(self, host=HOST_PORT[0], port=HOST_PORT[1], timeout=1.5, verbose=False):
        self._host = host
        self._port = port
        self._timeout = timeout
        self._verbose = verbose
        self._selected = False
        # The pty bridge drives the console from a single loop, but keep the lock
        # so accidental concurrent use cannot interleave XVC transactions.
        self._lock = threading.RLock()
        self._connect()

    # --- connection --------------------------------------------------------
    def _connect(self):
        self.s = socket.create_connection((self._host, self._port), timeout=5)
        self.s.settimeout(self._timeout)
        self.s.sendall(b"getinfo:")
        self.info = self._rx(20).decode(errors="replace").strip()
        self._selected = False

    def reconnect(self):
        try:
            self.s.close()
        except OSError:
            pass
        time.sleep(0.2)
        self._connect()

    def _rx(self, n):
        buf = b""
        while len(buf) < n:
            c = self.s.recv(n - len(buf))
            if not c:
                raise OSError("connection closed")
            buf += c
        return buf

    # --- raw transport -----------------------------------------------------
    def shift(self, tms, tdi):
        with self._lock:
            try:
                return self._shift(tms, tdi)
            except (socket.timeout, OSError) as e:
                if self._verbose:
                    print("# XVC stall (%s), reconnecting" % e, file=sys.stderr)
                try:
                    self.reconnect()
                except OSError:
                    pass
                raise XVCStalled(str(e))

    def _shift(self, tms, tdi):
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

    # --- TAP helpers -------------------------------------------------------
    def reset(self):
        self.shift([1] * 6, [0] * 6)
        self.shift([0], [0])

    def shift_ir(self, value, nbits=6):
        tms = [1, 1, 0, 0] + [0] * (nbits - 1) + [1] + [1, 0]
        tdi = [0, 0, 0, 0] + [(value >> k) & 1 for k in range(nbits)] + [0, 0]
        return self.shift(tms, tdi)[4:4 + nbits]

    def shift_dr(self, value, nbits):
        tms = [1, 0, 0] + [0] * (nbits - 1) + [1] + [1, 0]
        tdi = [0, 0, 0] + [(value >> k) & 1 for k in range(nbits)] + [0, 0]
        return self.shift(tms, tdi)[3:3 + nbits]

    @staticmethod
    def pack(bits):
        return sum(b << k for k, b in enumerate(bits))

    def select(self):
        self.reset()
        self.shift_ir(USER)
        self._selected = True

    def _ensure_selected(self):
        if not self._selected:
            self.select()

    # --- console protocol --------------------------------------------------
    def status_word(self):
        """Raw 32-bit status, no retries (used by the bridge's tight loop)."""
        self._ensure_selected()
        return self.pack(self.shift_dr(0, 32))

    def command(self, value):
        self._ensure_selected()
        self.shift_dr(value, 256)

    def consume(self):
        self.command(0x01)

    def poll_byte(self):
        """Single non-blocking check; returns a byte or None."""
        st = self.status_word()
        if (st >> 8) & 1:
            self.consume()
            return st & 0xFF
        return None

    def read_byte(self, timeout=1.0):
        t0 = time.time()
        while time.time() - t0 < timeout:
            st = self.status_word()
            if (st >> 8) & 1:
                self.consume()
                return st & 0xFF
        return None

    def wait_rx_idle(self, timeout=2.0):
        """Block until the console has handed its last burst to the UART."""
        t0 = time.time()
        while time.time() - t0 < timeout:
            if not (self.status_word() >> 9) & 1:
                return True
        return False

    def burst(self, data, size=BURST_MAX, pace=0.0):
        # Without this the next burst overwrites the one still being drained and
        # the device sees a corrupt frame (CRC error).
        for i in range(0, len(data), size):
            chunk = data[i:i + size]
            self.wait_rx_idle()
            value = 0xB0 | (len(chunk) << 8)
            for k, b in enumerate(chunk):
                value |= b << (16 + 8 * k)
            self.command(value)
            if pace:
                time.sleep(pace)


def main():
    import argparse
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default=HOST_PORT[0])
    ap.add_argument("--port", type=int, default=HOST_PORT[1])
    ap.add_argument("--timeout", type=float, default=30.0,
                    help="seconds to read (0 = until Ctrl-C)")
    ap.add_argument("--send", default=None)
    ap.add_argument("--interactive", action="store_true")
    args = ap.parse_args()

    j = XVC(args.host, args.port)
    print("# bridge: %s" % j.info, file=sys.stderr)
    j.select()

    if args.interactive:
        return interactive(j)

    st = j.status_word()
    if (st >> 24) & 0xFF != MAGIC:
        print("# no console found (magic 0x%02X) - is the LiteX bitstream loaded?"
              % ((st >> 24) & 0xFF), file=sys.stderr)
        return 1

    if args.send:
        j.burst(args.send.encode().decode("unicode_escape").encode("latin-1"))
        print("# pushed %d bytes" % len(args.send), file=sys.stderr)

    start = time.time()
    total = 0
    idle = 0
    print("# reading console%s"
          % ("" if args.timeout == 0 else " for %.0f s" % args.timeout), file=sys.stderr)
    try:
        while args.timeout == 0 or time.time() - start < args.timeout:
            b = j.read_byte(timeout=0.2)
            if b is not None:
                sys.stdout.write(chr(b))
                sys.stdout.flush()
                total += 1
                idle = 0
            else:
                idle += 1
                if idle > 400:
                    break
    except KeyboardInterrupt:
        pass
    print("", file=sys.stderr)
    print("# %d bytes received" % total, file=sys.stderr)
    return 0 if total else 1


def interactive(j):
    import termios
    import tty
    import select as _select

    fd = sys.stdin.fileno()
    old = termios.tcgetattr(fd)
    tty.setraw(fd)
    j.burst(b"\r")   # ask the guest for a fresh prompt
    print("# interactive - Ctrl-C to quit", file=sys.stderr)
    try:
        while True:
            for _ in range(64):        # keep the receive side busy between keys
                b = j.poll_byte()
                if b is None:
                    break
                sys.stdout.write(chr(b))
                sys.stdout.flush()
            r, _, _ = _select.select([fd], [], [], 0.01)
            if r:
                ch = os.read(fd, 1)
                if ch == b"\x03":
                    break
                if ch:
                    j.burst(ch, size=1)
    except KeyboardInterrupt:
        pass
    finally:
        termios.tcsetattr(fd, termios.TCSADRAIN, old)
        print("", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
