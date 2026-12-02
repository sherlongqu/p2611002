#!/usr/bin/env python3
"""Boot a payload over the JTAG console with chunked serial-boot sessions.

A single serial boot session stops being answered after roughly 7 MB, so the
transfer is cut into chunks that each get their own session:

    enter serialboot -> upload CHUNK bytes -> ABORT -> back to the console -> repeat
    ... then JUMP to the payload once everything is in place.

usage:
    python scripts/litex_sfl_chunk_boot.py build/linux/fw_payload.bin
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
    ap.add_argument("--chunk", type=int, default=4 * 1024 * 1024)
    ap.add_argument("--follow", type=float, default=900.0)
    args = ap.parse_args()

    data = open(args.payload, "rb").read()
    base = int(args.address, 16)
    total = len(data)
    print("# %d bytes -> 0x%08X in %d chunk(s) of %d"
          % (total, base, (total + args.chunk - 1) // args.chunk, args.chunk),
          flush=True)

    b = Boot()
    t_all = time.time()
    off = 0
    while off < total:
        chunk = data[off:off + args.chunk]
        ok = False
        for attempt in range(3):
            if not b.wait_prompt(30):
                print("  no prompt, retrying", flush=True)
                continue
            if not b.enter_serialboot():
                print("  serialboot failed, retrying", flush=True)
                continue
            good = True
            t0 = time.time()
            for i in range(0, len(chunk), FRAME):
                block = chunk[i:i + FRAME]
                frame = make_frame(CMD_LOAD, (base + off + i).to_bytes(4, "big") + block)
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
                    print("  frame @%#x -> %s" % (base + off + i, reply), flush=True)
                    good = False
                    break
            if good:
                b.j.burst(make_frame(CMD_ABORT, b""), size=4)
                b.j.read_byte(timeout=2.0)
                ok = True
                break
            # drop the broken session and start over for this chunk
            b.j.burst(make_frame(CMD_ABORT, b""), size=4)
            time.sleep(0.5)
            try:
                b.j.reconnect()
                b.j.select()
            except OSError:
                pass
        if not ok:
            print("# chunk at %#x failed" % off, flush=True)
            return 1
        off += len(chunk)
        el = time.time() - t_all
        print("  %5.1f%%  %7.1f/%7.1f KiB  %5.1f KiB/s"
              % (100.0 * off / total, off / 1024, total / 1024, off / 1024 / max(el, 1e-6)),
              flush=True)

    print("# loaded, jumping to 0x%08X" % base, flush=True)
    if not b.wait_prompt(30) or not b.enter_serialboot():
        print("# cannot start the final session", flush=True)
        return 1
    b.j.burst(make_frame(CMD_JUMP, base.to_bytes(4, "big")), size=8)
    print("# jump sent", flush=True)
    b.follow(args.follow)
    return 0


if __name__ == "__main__":
    sys.exit(main())
