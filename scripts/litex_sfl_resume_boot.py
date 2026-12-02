#!/usr/bin/env python3
"""Boot a payload over the JTAG console, resuming after a lost reply.

The link occasionally drops a frame reply; once that happens the device's frame
parser is out of step and every following frame fails. Rather than cutting the
image into fixed chunks (which wastes the bytes already sent), this tracks the
last confirmed offset and, on a failure, aborts the session, re-enters serial
boot and continues from that offset.

usage:
    python scripts/litex_sfl_resume_boot.py build/linux/fw_payload.bin
"""
import argparse
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from litex_boot_payload import Boot  # noqa: E402
from litex_sfl_upload import make_frame, CMD_LOAD, CMD_ABORT, CMD_JUMP  # noqa: E402

FRAME = 251


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("payload")
    ap.add_argument("--address", default="0x40000000")
    ap.add_argument("--follow", type=float, default=900.0)
    ap.add_argument("--max-restarts", type=int, default=20)
    args = ap.parse_args()

    data = open(args.payload, "rb").read()
    base = int(args.address, 16)
    total = len(data)
    print("# %d bytes -> 0x%08X" % (total, base), flush=True)

    b = Boot()
    t_all = time.time()
    off = 0
    restarts = 0

    def enter():
        for _ in range(3):
            if b.wait_prompt(30) and b.enter_serialboot():
                return True
            time.sleep(0.3)
        return False

    while off < total:
        if not enter():
            print("# cannot enter serial boot", flush=True)
            return 1
        failed = False
        while off < total:
            block = data[off:off + FRAME]
            frame = make_frame(CMD_LOAD, (base + off).to_bytes(4, "big") + block)
            for k in range(0, len(frame), 30):
                b.j.burst(frame[k:k + 30], size=30)
            reply = None
            t1 = time.time()
            while time.time() - t1 < 1.0:
                r = b.j.read_byte(timeout=0.05)
                if r is None:
                    continue
                if r in (ord("K"), ord("C"), ord("U")):
                    reply = chr(r)
                    break
            if reply != "K":
                print("  lost at 0x%08X (reply %r), resuming" % (base + off, reply), flush=True)
                failed = True
                break
            off += len(block)
            if (off // FRAME) % 20000 == 0:
                el = time.time() - t_all
                print("  %5.1f%%  %7.1f/%7.1f KiB  %5.1f KiB/s  restarts=%d"
                      % (100.0 * off / total, off / 1024, total / 1024,
                         off / 1024 / max(el, 1e-6), restarts), flush=True)
        if failed:
            b.j.burst(make_frame(CMD_ABORT, b""), size=4)
            time.sleep(0.3)
            restarts += 1
            if restarts > args.max_restarts:
                print("# too many restarts", flush=True)
                return 1
            try:
                b.j.reconnect()
                b.j.select()
            except OSError:
                pass

    el = time.time() - t_all
    print("# loaded %d bytes in %.0f s (%.1f KiB/s), restarts=%d"
          % (total, el, total / 1024 / el, restarts), flush=True)
    if not enter():
        print("# cannot enter the final session", flush=True)
        return 1
    b.j.burst(make_frame(CMD_JUMP, base.to_bytes(4, "big")), size=8)
    print("# jumped to 0x%08X" % base, flush=True)
    b.follow(args.follow)
    return 0


if __name__ == "__main__":
    sys.exit(main())
