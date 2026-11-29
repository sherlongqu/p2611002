#!/usr/bin/env python3
"""Read (and optionally write) the SoC console over the JTAG chain.

The design taps everything the CPU writes to UART_DATA into a 256-byte FIFO that
is exposed through a BSCANE2 register (rtl/jtag_uart.v), so a console is
available on a board whose UART pins are not wired to anything.

Protocol (USER1, IR 0x02): the low 4 bits of the shifted-in word select the
operation, latched on Update-DR; the value comes back on the next DR access.

    sel 0/1 : status = {magic 0x5, 4'h0, tx_count, rx_pending, tx_full, 2'b00,
                        4'h0, head_byte}
    sel 2   : pop one captured byte
    sel 3   : push bits[7:0] to the CPU as a received byte

usage:
    python scripts/jtag_console.py                     # 20 s, print everything
    python scripts/jtag_console.py --timeout 0         # until Ctrl-C
    python scripts/jtag_console.py --send "hello\\n"   # type at the SoC
    python scripts/jtag_console.py --interactive       # type live (Ctrl-C quits)
    python scripts/jtag_console.py --host 127.0.0.1 --port 2542

exit code 0 if anything was received, 1 otherwise.
"""
import os
import select as _select
import socket
import struct
import sys
import time

HOST = "127.0.0.1"
PORT = 2542
TIMEOUT = 20.0

USER1 = 0x02
SEL_STATUS, SEL_WORD, SEL_POP4, SEL_PUSH, SEL_POP1 = 0, 1, 2, 3, 4
MAGIC = 0x5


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
        self.reset()
        self.shift_ir(USER1)
        self.shift_dr(sel << 8, 32)     # latches the selector on Update-DR
        return self.pack(self.shift_dr(sel << 8, 32))

    def do_sel(self, sel, value=0):
        """One DR access: the returned data is stale, the side effect is what matters."""
        self.reset()
        self.shift_ir(USER1)
        return self.pack(self.shift_dr((sel << 8) | value, 32))


def interactive(j):
    """Live console: forward stdin bytes to the SoC and print what comes back."""
    import termios
    import tty

    fd = sys.stdin.fileno()
    old = termios.tcgetattr(fd)
    tty.setraw(fd)
    print("# interactive - Ctrl-C to quit", file=sys.stderr)
    try:
        while True:
            r, _, _ = _select.select([fd], [], [], 0.02)
            if r:
                ch = os.read(fd, 1)
                if ch == b"\x03":
                    break
                if ch:
                    j.do_sel(SEL_PUSH, ch[0])
            st = j.read_sel(SEL_STATUS)
            if (st >> 16) & 0xFF:
                sys.stdout.write(chr(st & 0xFF))
                sys.stdout.flush()
                j.do_sel(SEL_POP)
    except KeyboardInterrupt:
        pass
    finally:
        termios.tcsetattr(fd, termios.TCSADRAIN, old)
        print("", file=sys.stderr)
    return 0


def main():
    global HOST, PORT, TIMEOUT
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
                HOST = v
            elif a == "--port":
                PORT = int(v)
            elif a == "--timeout":
                TIMEOUT = float(v)
            else:
                to_send = v.encode("utf-8").decode("unicode_escape").encode("latin-1")
        elif a == "--interactive":
            do_interactive = True
        else:
            sys.exit("unknown argument %r" % a)
        i += 1

    j = XVC(HOST, PORT)
    print("# bridge: %s" % j.info, file=sys.stderr)

    st = j.read_sel(SEL_STATUS)
    if (st >> 28) & 0xF != MAGIC:
        print("# no JTAG console found (magic 0x%X) - is the SoC bitstream loaded?"
              % ((st >> 28) & 0xF), file=sys.stderr)
        return 1

    if do_interactive:
        return interactive(j)

    for b in to_send:
        j.do_sel(SEL_PUSH, b)
    if to_send:
        print("# sent %d bytes" % len(to_send), file=sys.stderr)

    start = time.time()
    total = 0
    print("# reading console%s"
          % ("" if TIMEOUT == 0 else " for %.0f s" % TIMEOUT), file=sys.stderr)
    try:
        while TIMEOUT == 0 or time.time() - start < TIMEOUT:
            st = j.read_sel(SEL_STATUS)
            count = (st >> 16) & 0xFF
            if count >= 4:
                word = j.read_sel(SEL_WORD)
                for k in range(4):
                    sys.stdout.write(chr((word >> (8 * k)) & 0xFF))
                sys.stdout.flush()
                total += 4
                j.do_sel(SEL_POP4)
            elif count:
                sys.stdout.write(chr(st & 0xFF))
                sys.stdout.flush()
                total += 1
                j.do_sel(SEL_POP1)
            else:
                time.sleep(0.02)
    except KeyboardInterrupt:
        pass

    print("", file=sys.stderr)
    print("# %d bytes received" % total, file=sys.stderr)
    return 0 if total else 1


if __name__ == "__main__":
    sys.exit(main())
