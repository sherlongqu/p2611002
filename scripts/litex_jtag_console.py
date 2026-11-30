#!/usr/bin/env python3
"""Console for a LiteX SoC whose UART runs over JTAG (uart_name="jtag_uart").

LiteX's JTAGPHY shift-register wire format is `data_width + 3` bits, LSB first
(data_width = 8 here, so 11 bits per byte):

    host -> target:  [0] TX ready, [1..8] RX data, [9] RX valid, [10] padding
    target -> host:  [0] RX ready, [1..8] TX data, [9] TX valid, [10] padding

Because the format is a plain shift register we can move many frames in a single
XVC transaction: enter Shift-DR once, shift N*11 bits, leave. One transaction
costs ~100 ms over the cable, so batching is what makes a boot log readable.

usage:
    python scripts/litex_jtag_console.py --timeout 20
    python scripts/litex_jtag_console.py --send "help\\n" --timeout 10
    python scripts/litex_jtag_console.py --frames 128     # bytes per transaction

exit code 0 if anything was received.
"""
import socket
import struct
import sys
import time

HOST_PORT = ("127.0.0.1", 2542)
USER1 = 0x02
FRAME_BITS = 11
BYTE_BITS = 8


class XVC:
    def __init__(self, host, port):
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
        tdi = [0, 0, 0, 0] + [(value >> k) & 1 for k in range(nbits)] + [0, 0, 0]
        return self.shift(tms, tdi)[4:4 + nbits]


class JTAGPHY:
    """Byte pipe over LiteX's JTAGPHY."""

    def __init__(self, xvc):
        self.j = xvc

    def xfer(self, send_bytes, frames):
        """Shift `frames` byte-slots; returns list of received bytes (may be short)."""
        nbits = frames * FRAME_BITS
        tms = [1, 1, 0, 0] + [0] * (nbits - 1) + [1] + [1, 0]
        tdi = [0, 0, 0, 0]

        for k in range(frames):
            b = send_bytes[k] if k < len(send_bytes) else None
            tdi.append(1 if b is not None else 0)                 # bit0: TX ready
            for i in range(BYTE_BITS):
                tdi.append((b >> i) & 1 if b is not None else 0)   # bits1..8
            tdi.append(1 if b is not None else 0)                 # bit9: RX valid
            tdi.append(0)                                          # bit10: padding
        tdi += [0, 0, 0]

        raw = self.j.shift(tms, tdi)[4:4 + nbits]

        out = []
        for k in range(frames):
            f = raw[k * FRAME_BITS:(k + 1) * FRAME_BITS]
            if f[9]:
                out.append(sum(f[1 + i] << i for i in range(BYTE_BITS)))
        return out

    def arm(self):
        self.j.reset()
        self.j.shift_ir(USER1)


def main():
    host, port = HOST_PORT
    timeout = 20.0
    frames = 64
    to_send = b""
    args = sys.argv[1:]
    i = 0
    while i < len(args):
        a = args[i]
        if a in ("--host", "--port", "--timeout", "--frames", "--send"):
            i += 1
            v = args[i]
            if a == "--host":
                host = v
            elif a == "--port":
                port = int(v)
            elif a == "--timeout":
                timeout = float(v)
            elif a == "--frames":
                frames = int(v)
            else:
                to_send = v.encode().decode("unicode_escape").encode("latin-1")
        else:
            sys.exit("unknown argument %r" % a)
        i += 1

    j = XVC(host, port)
    print("# bridge: %s" % j.info, file=sys.stderr)
    phy = JTAGPHY(j)

    start = time.time()
    total = 0
    pending = bytearray(to_send)
    print("# reading LiteX JTAG console%s"
          % ("" if timeout == 0 else " for %.0f s" % timeout), file=sys.stderr)
    try:
        while timeout == 0 or time.time() - start < timeout:
            phy.arm()
            chunk = bytes(pending[:frames])
            del pending[:len(chunk)]
            got = phy.xfer(chunk, frames)
            if got:
                sys.stdout.write(bytes(got).decode("latin-1"))
                sys.stdout.flush()
                total += len(got)
            elif not chunk and not pending:
                time.sleep(0.01)
    except KeyboardInterrupt:
        pass

    print("", file=sys.stderr)
    print("# %d bytes received" % total, file=sys.stderr)
    return 0 if total else 1


if __name__ == "__main__":
    sys.exit(main())
