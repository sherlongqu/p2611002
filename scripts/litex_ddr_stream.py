#!/usr/bin/env python3
"""Stream a payload into DDR3 through the bare-metal loader.

The loader (fw/ddr_loader.c, running at 0x7F000000) takes a 16-byte header and
then raw bytes, writing them straight to DDR3. No framing, no acknowledgements:
the console's hardware handshake provides the flow control, so the link runs at
its full rate (~36 KiB/s measured).

usage:
    python scripts/litex_ddr_stream.py fw_payload.bin 0x40000000
"""
import argparse
import os
import struct
import sys
import time
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from litex_jtag_console import XVC, XVCStalled, BURST_MAX  # noqa: E402

MAGIC = 0x4C443352  # "2DRL"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("file")
    ap.add_argument("address", nargs="?", default="0x40000000")
    ap.add_argument("--burst", type=int, default=BURST_MAX)
    ap.add_argument("--no-crc", action="store_true")
    args = ap.parse_args()

    data = open(args.file, "rb").read()
    addr = int(args.address, 16)
    crc = 0 if args.no_crc else (zlib.crc32(data) & 0xFFFFFFFF)

    j = XVC()
    j.select()
    print("# bridge: %s" % j.info, file=sys.stderr)

    header = struct.pack("<IIII", MAGIC, len(data), addr, crc)
    print("# streaming %d bytes to 0x%08X (crc 0x%08X)"
          % (len(data), addr, crc), file=sys.stderr)

    t0 = time.time()
    j.burst(header, size=8)
    sent = 0
    step = 512 * 1024
    try:
        for off in range(0, len(data), step):
            chunk = data[off:off + step]
            j.burst(chunk, size=args.burst)
            sent += len(chunk)
            el = time.time() - t0
            print("  %5.1f%%  %7.1f/%7.1f KiB  %5.1f KiB/s"
                  % (100.0 * sent / len(data), sent / 1024, len(data) / 1024,
                     sent / 1024 / max(el, 1e-6)), flush=True)
    except XVCStalled as e:
        print("# link stalled after %d bytes: %s" % (sent, e), file=sys.stderr)
        return 1

    print("# done in %.0f s (%.1f KiB/s)"
          % (time.time() - t0, len(data) / 1024 / (time.time() - t0)), file=sys.stderr)

    # read whatever the loader prints, then the kernel's output
    deadline = time.time() + 30
    while time.time() < deadline:
        b = j.read_byte(timeout=0.5)
        if b is not None:
            sys.stdout.write(chr(b))
            sys.stdout.flush()
            deadline = time.time() + 30
    return 0


if __name__ == "__main__":
    sys.exit(main())
