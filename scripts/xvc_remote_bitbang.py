#!/usr/bin/env python3
"""remote_bitbang bridge: OpenOCD <-> our XVC daemon <-> CH347 <-> FPGA.

OpenOCD's `remote_bitbang` adapter speaks a trivial ASCII protocol over TCP: one
character per TCK cycle ('0'-'7' = {TMS,TDI} clocked once, 'R' = read TDO). Our
XVC daemon already exposes a raw JTAG shift, so this bridges the two and makes
the whole LiteX/OpenOCD toolchain (`litex_server --jtag`, `litex_term`, jtagstream)
usable without an FT2232 cable.

Each received batch of characters becomes ONE XVC shift, so an 11-bit JTAG scan
costs a single round trip rather than eleven.

usage:
    python3 scripts/xvc_remote_bitbang.py --port 6000 --xvc-port 2542
    openocd -f scripts/openocd_xvc.cfg
"""
import argparse
import socket
import struct
import sys
import threading


class XVC:
    """Minimal XVC client (getinfo / shift)."""

    def __init__(self, host, port):
        self.host = host
        self.port = port
        self.s = None
        self.lock = threading.Lock()

    def _connect(self):
        s = socket.create_connection((self.host, self.port), timeout=30)
        s.sendall(b"getinfo:")
        info = self._rx(s, 20)
        if not info.startswith(b"xvcServer"):
            raise RuntimeError("not an XVC server: %r" % info)
        return s

    @staticmethod
    def _rx(s, n):
        buf = b""
        while len(buf) < n:
            c = s.recv(n - len(buf))
            if not c:
                raise RuntimeError("connection closed")
            buf += c
        return buf

    def shift(self, tms, tdi):
        with self.lock:
            for attempt in (1, 2):
                try:
                    if self.s is None:
                        self.s = self._connect()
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
                    raw = self._rx(self.s, nb)
                    return [(raw[k // 8] >> (k % 8)) & 1 for k in range(n)]
                except (OSError, RuntimeError):
                    try:
                        self.s.close()
                    except Exception:
                        pass
                    self.s = None
                    if attempt == 2:
                        raise


def serve_client(conn, xvc):
    """remote_bitbang with small shift batches.

    The CH347 backend mishandles a one-bit shift (it returns 0xFF regardless of
    TDO), so single clocks cannot be forwarded verbatim; instead we collect up to
    BATCH characters and issue one multi-bit shift, which is the path that is
    known good. The batch is kept small so OpenOCD's reply buffer never fills.
    """
    BATCH = 32
    last_tdo = 0
    try:
        while True:
            data = conn.recv(BATCH)
            if not data:
                break

            tms, tdi, replies = [], [], []
            done = False
            for c in data:
                if 0x30 <= c <= 0x37:
                    v = c - 0x30
                    tms.append((v >> 1) & 1)      # bit1 = TMS
                    tdi.append(v & 1)             # bit0 = TDI
                    replies.append(len(tms) - 1)
                elif c == 0x52:                    # 'R'
                    replies.append(-1)
                elif c == 0x51:                    # 'Q'
                    done = True
                    break

            if tms:
                bits = xvc.shift(tms, tdi)
                out = bytearray()
                for idx in replies:
                    if idx >= 0:
                        last_tdo = bits[idx]
                    out.append(0x31 if last_tdo else 0x30)
                conn.sendall(bytes(out))
            elif replies:
                conn.sendall(b"".join(b"1" if last_tdo else b"0" for _ in replies))
            if done:
                break
    finally:
        conn.close()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="127.0.0.1", help="listen address")
    ap.add_argument("--port", type=int, default=6000, help="remote_bitbang port")
    ap.add_argument("--xvc-host", default="127.0.0.1")
    ap.add_argument("--xvc-port", type=int, default=2542)
    args = ap.parse_args()

    xvc = XVC(args.xvc_host, args.xvc_port)

    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    srv.bind((args.host, args.port))
    srv.listen(4)
    print("# remote_bitbang on %s:%d -> XVC %s:%d"
          % (args.host, args.port, args.xvc_host, args.xvc_port), file=sys.stderr)

    try:
        while True:
            conn, addr = srv.accept()
            print("# client %s:%d" % addr, file=sys.stderr)
            t = threading.Thread(target=serve_client, args=(conn, xvc), daemon=True)
            t.start()
    except KeyboardInterrupt:
        pass
    finally:
        srv.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
