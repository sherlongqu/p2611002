#!/usr/bin/env python3
"""Console for the LiteX SoC on this board.

LiteX's JTAGPHY transmit path never releases a byte on this design (the UART TX
FIFO ends up with valid=1 while the PHY side never pops), so the SoC carries a
small replacement (`JtagConsole` in litex/xc7k325t_linux.py) that taps the UART
transmit stream with proper backpressure and exposes one byte at a time on a
private JTAG chain.

Protocol (USER2, IR 0x03 by default):

    status word: [31:24] magic 0xC, [8] byte_ready, [7:0] last byte
    shift bit0=1 on Update-DR  -> consume the byte
    shift bit0=0               -> re-arm

usage:
    python scripts/litex_jtag_console.py --interactive     # live shell (Ctrl-C quits)
    python scripts/litex_jtag_console.py --timeout 30      # just watch
    python scripts/litex_jtag_console.py --send "help\\r" --timeout 10

exit code 0 if anything was received.
"""
import os
import select as _select
import socket
import struct
import sys
import time

HOST_PORT = ("127.0.0.1", 2542)
USER = 0x03           # chain 2: the JtagConsole (chain 3 does not answer here)
MAGIC = 0xC


class XVC:
    def __init__(self, host, port):
        self._selected = False
        self.s = socket.create_connection((host, port), timeout=30)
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
        # Selecting the instruction once and then running back-to-back DR scans is
        # both faster and, more importantly, correct: resetting the TAP between
        # scans corrupts the data (measured: 699 mangled bytes vs 1529 clean ones
        # for the same help output).
        self.reset()
        self.shift_ir(USER)
        self._selected = True

    def status(self):
        if not self._selected:
            self.select()
        return self.pack(self.shift_dr(0, 32))

    def command(self, value):
        # 256-bit wide shift register: a short write would leave the host bits in
        # the upper half and the command would never be decoded.
        if not self._selected:
            self.select()
        self.shift_dr(value, 256)

    def wait_rx_idle(self, timeout=2.0):
        t0 = time.time()
        while time.time() - t0 < timeout:
            if not (self.status() >> 9) & 1:
                return True
        return False

    def burst(self, data, size=30):
        for i in range(0, len(data), size):
            chunk = data[i:i + size]
            self.wait_rx_idle()
            value = 0xB0 | (len(chunk) << 8)
            for k, b in enumerate(chunk):
                value |= b << (16 + 8 * k)
            self.command(value)

    def consume(self):
        self.command(0x01)

    def read_byte(self, timeout=1.0):
        import time as _t
        t0 = _t.time()
        while _t.time() - t0 < timeout:
            st = self.status()
            if (st >> 8) & 1:
                self.consume()
                return st & 0xFF
        return None


def interactive(j):
    """Live shell: forward keystrokes, print whatever the BIOS sends back."""
    import termios
    import tty

    fd = sys.stdin.fileno()
    old = termios.tcgetattr(fd)
    tty.setraw(fd)
    print("# interactive - Ctrl-C to quit", file=sys.stderr)
    try:
        while True:
            r, _, _ = _select.select([fd], [], [], 0.01)
            if r:
                ch = os.read(fd, 1)
                if ch == b"\x03":
                    break
                j.burst(ch)
            st = j.status()
            if (st >> 8) & 1:
                sys.stdout.write(chr(st & 0xFF))
                sys.stdout.flush()
                j.consume()
    except KeyboardInterrupt:
        pass
    finally:
        termios.tcsetattr(fd, termios.TCSADRAIN, old)
        print("", file=sys.stderr)
    return 0


def main():
    host, port = HOST_PORT
    timeout = 30.0
    to_send = b""
    do_interactive = False
    args = sys.argv[1:]
    i = 0
    while i < len(args):
        a = args[i]
        if a in ("--host", "--port", "--timeout", "--send"):
            i += 1
            v = args[i]
            if a == "--host":
                host = v
            elif a == "--port":
                port = int(v)
            elif a == "--timeout":
                timeout = float(v)
            else:
                to_send = v.encode().decode("unicode_escape").encode("latin-1")
        elif a == "--interactive":
            do_interactive = True
        else:
            sys.exit("unknown argument %r" % a)
        i += 1

    j = XVC(host, port)
    print("# bridge: %s" % j.info, file=sys.stderr)

    j.select()
    st = j.status()
    if (st >> 24) & 0xFF != MAGIC:
        print("# no console found (magic 0x%02X) - is the LiteX bitstream loaded?"
              % ((st >> 24) & 0xFF), file=sys.stderr)
        return 1

    # Push bytes to the CPU: bit1 = push, bits[15:8] = data. The SoC latches the
    # byte, hands it to the UART receive FIFO and holds it until accepted.
    if do_interactive:
        return interactive(j)

    j.burst(to_send)
    if to_send:
        print("# pushed %d bytes" % len(to_send), file=sys.stderr)

    start = time.time()
    total = 0
    idle = 0
    print("# reading console%s"
          % ("" if timeout == 0 else " for %.0f s" % timeout), file=sys.stderr)
    try:
        while timeout == 0 or time.time() - start < timeout:
            st = j.status()
            if (st >> 8) & 1:
                sys.stdout.write(chr(st & 0xFF))
                sys.stdout.flush()
                total += 1
                idle = 0
                j.consume()
            else:
                idle += 1
                if idle > 400:
                    break
    except KeyboardInterrupt:
        pass

    print("", file=sys.stderr)
    print("# %d bytes received" % total, file=sys.stderr)
    return 0 if total else 1


if __name__ == "__main__":
    sys.exit(main())
