#!/usr/bin/env python3
"""Load a payload into DDR3 and boot it, over the JTAG console.

Steps, all in one process so no console/loader state is lost in between:
  1. enter the BIOS serial boot and upload the tiny DDR loader to 0x7F000000,
  2. jump to it and wait for its banner,
  3. stream the payload (header + raw bytes) at full link speed,
  4. stay attached and print whatever the payload produces.

usage:
    python scripts/litex_boot_payload.py build/linux/fw_payload.bin
"""
import argparse
import os
import struct
import sys
import time
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from litex_jtag_console import XVC, XVCStalled  # noqa: E402
from litex_sfl_upload import make_frame, CMD_LOAD, CMD_JUMP, MAGIC_REQ, SFL_MAGIC_ACK  # noqa: E402

LOADER_ADDR = 0x7F000000
MAGIC = 0x4C443352


class Boot:
    def __init__(self):
        self.j = XVC()
        self.j.select()

    # --- console helpers ---------------------------------------------------
    def drain(self, quiet=0.4):
        last = time.time()
        while time.time() - last < quiet:
            if self.j.read_byte(timeout=0.05) is not None:
                last = time.time()

    def wait_prompt(self, timeout=60.0):
        buf = bytearray()
        t0 = time.time()
        last_poke = 0.0
        while time.time() - t0 < timeout:
            if time.time() - last_poke > 1.2:
                self.j.burst(b"\r", size=1)
                last_poke = time.time()
            b = self.j.read_byte(timeout=0.2)
            if b is None:
                continue
            buf.append(b)
            if len(buf) > 96:
                del buf[:-96]
            if buf.endswith(b"litex\x1b[0m> ") or buf.endswith(b"litex> "):
                return True
        return False

    def enter_serialboot(self):
        self.drain(0.6)
        for ch in b"serialboot\r":
            self.j.burst(bytes([ch]))
            time.sleep(0.02)
        buf = bytearray()
        t0 = time.time()
        while time.time() - t0 < 3.0:
            b = self.j.read_byte(timeout=0.05)
            if b is None:
                continue
            buf.append(b)
            if buf.endswith(MAGIC_REQ):
                self.j.burst(SFL_MAGIC_ACK, size=14)
                time.sleep(0.05)
                return True
        return False

    def upload_loader(self, path):
        data = open(path, "rb").read()
        ok = 0
        for i in range(0, len(data), 128):
            block = data[i:i + 128]
            frame = make_frame(CMD_LOAD, (LOADER_ADDR + i).to_bytes(4, "big") + block)
            self.j.burst(frame, size=30)
            if self.j.read_byte(timeout=0.4) == ord("K"):
                ok += 1
            else:
                return False
        return ok == (len(data) + 127) // 128

    def run_loader(self):
        self.j.burst(make_frame(CMD_JUMP, LOADER_ADDR.to_bytes(4, "big")), size=8)
        time.sleep(1.0)
        # The loader is deliberately silent, so there is no banner to wait for;
        # drain whatever the BIOS printed on its way out and go straight on.
        self.drain(0.3)
        return True

    # --- bulk transfer -----------------------------------------------------
    def stream(self, data, address, burst=30):
        header = struct.pack("<IIII", MAGIC, len(data), address,
                             zlib.crc32(data) & 0xFFFFFFFF)
        self.j.burst(header, size=8)
        t0 = time.time()
        sent = 0
        step = 256 * 1024
        seen = bytearray()
        for off in range(0, len(data), step):
            chunk = data[off:off + step]
            # Push in small pieces and drain the device after each one: the loader
            # prints as it goes, and if nobody reads, it blocks in putc() and stops
            # consuming, which stalls the whole transfer.
            for i in range(0, len(chunk), 30 * 64):
                self.j.burst(chunk[i:i + 30 * 64], size=burst)
                while True:
                    b = self.j.poll_byte()
                    if b is None:
                        break
                    seen.append(b)
            sent += len(chunk)
            el = time.time() - t0
            print("  %5.1f%%  %7.1f/%7.1f KiB  %5.1f KiB/s"
                  % (100.0 * sent / len(data), sent / 1024, len(data) / 1024,
                     sent / 1024 / max(el, 1e-6)), flush=True)
        if seen:
            print("# device said: %r" % bytes(seen)[:200], file=sys.stderr)
        print("# transferred in %.0f s (%.1f KiB/s)"
              % (time.time() - t0, len(data) / 1024 / (time.time() - t0)),
              file=sys.stderr)

    def follow(self, seconds=120):
        deadline = time.time() + seconds
        while time.time() < deadline:
            b = self.j.read_byte(timeout=0.5)
            if b is not None:
                sys.stdout.write(chr(b))
                sys.stdout.flush()
                deadline = time.time() + seconds


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("payload")
    ap.add_argument("--address", default="0x40000000")
    ap.add_argument("--loader", default="fw/ddr_loader.bin")
    ap.add_argument("--follow", type=float, default=180.0)
    args = ap.parse_args()

    b = Boot()
    print("# %s" % b.j.info, file=sys.stderr)

    if not b.wait_prompt():
        print("# no BIOS prompt", file=sys.stderr)
        return 1
    if not b.enter_serialboot():
        print("# device did not request a serial boot", file=sys.stderr)
        return 1
    if not b.upload_loader(args.loader):
        print("# loader upload failed", file=sys.stderr)
        return 1
    print("# loader uploaded", file=sys.stderr)
    if not b.run_loader():
        return 1
    print("# loader running", file=sys.stderr)

    data = open(args.payload, "rb").read()
    addr = int(args.address, 16)
    print("# streaming %d bytes to 0x%08X" % (len(data), addr), file=sys.stderr)
    try:
        b.stream(data, addr)
    except XVCStalled as e:
        print("# link stalled: %s" % e, file=sys.stderr)
        return 1

    print("# waiting for the payload to boot", file=sys.stderr)
    b.follow(args.follow)
    return 0


if __name__ == "__main__":
    sys.exit(main())
