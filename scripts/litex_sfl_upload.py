#!/usr/bin/env python3
"""Chunked SFL upload over the JTAG console.

The CH347 link stops accepting bytes roughly 1.2 MB (about 90 s) into a transfer,
and the device then reports a frame timeout. Rather than fight it, this uploads in
chunks: each chunk gets its own serial boot session which is closed with
SFL_CMD_ABORT, so no single session ever runs long enough to hit the wall.

usage:
    python scripts/litex_sfl_upload.py FILE BASE_ADDR [--chunk 1048576]
    python scripts/litex_sfl_upload.py fw_payload.bin 0x40000000
"""
import argparse
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from litex_jtag_console import XVC, XVCStalled  # noqa: E402

MAGIC_REQ = b"sL5DdSMmkekro\n"
MAGIC_ACK = b"sL5DdSMmkekro\n"  # placeholder, replaced below

SFL_MAGIC_ACK = b"z6IHG7cYDID6o\n"
CMD_ABORT, CMD_LOAD, CMD_JUMP = 0x00, 0x01, 0x02
ACK_OK = ord("K")

CRC_TABLE = [
    0x0000, 0x1021, 0x2042, 0x3063, 0x4084, 0x50A5, 0x60C6, 0x70E7,
    0x8108, 0x9129, 0xA14A, 0xB16B, 0xC18C, 0xD1AD, 0xE1CE, 0xF1EF,
    0x1231, 0x0210, 0x3273, 0x2252, 0x52B5, 0x4294, 0x72F7, 0x62D6,
    0x9339, 0x8318, 0xB37B, 0xA35A, 0xD3BD, 0xC39C, 0xF3FF, 0xE3DE,
    0x2462, 0x3443, 0x0420, 0x1401, 0x64E6, 0x74C7, 0x44A4, 0x5485,
    0xA56A, 0xB54B, 0x8528, 0x9509, 0xE5EE, 0xF5CF, 0xC5AC, 0xD58D,
    0x3653, 0x2672, 0x1611, 0x0630, 0x76D7, 0x66F6, 0x5695, 0x46B4,
    0xB75B, 0xA77A, 0x9719, 0x8738, 0xF7DF, 0xE7FE, 0xD79D, 0xC7BC,
    0x48C4, 0x58E5, 0x6886, 0x78A7, 0x0840, 0x1861, 0x2802, 0x3823,
    0xC9CC, 0xD9ED, 0xE98E, 0xF9AF, 0x8948, 0x9969, 0xA90A, 0xB92B,
    0x5AF5, 0x4AD4, 0x7AB7, 0x6A96, 0x1A71, 0x0A50, 0x3A33, 0x2A12,
    0xDBFD, 0xCBDC, 0xFBBF, 0xEB9E, 0x9B79, 0x8B58, 0xBB3B, 0xAB1A,
    0x6CA6, 0x7C87, 0x4CE4, 0x5CC5, 0x2C22, 0x3C03, 0x0C60, 0x1C41,
    0xEDAE, 0xFD8F, 0xCDEC, 0xDDCD, 0xAD2A, 0xBD0B, 0x8D68, 0x9D49,
    0x7E97, 0x6EB6, 0x5ED5, 0x4EF4, 0x3E13, 0x2E32, 0x1E51, 0x0E70,
    0xFF9F, 0xEFBE, 0xDFDD, 0xCFFC, 0xBF1B, 0xAF3A, 0x9F59, 0x8F78,
    0x9188, 0x81A9, 0xB1CA, 0xA1EB, 0xD10C, 0xC12D, 0xF14E, 0xE16F,
    0x1080, 0x00A1, 0x30C2, 0x20E3, 0x5004, 0x4025, 0x7046, 0x6067,
    0x83B9, 0x9398, 0xA3FB, 0xB3DA, 0xC33D, 0xD31C, 0xE37F, 0xF35E,
    0x02B1, 0x1290, 0x22F3, 0x32D2, 0x4235, 0x5214, 0x6277, 0x7256,
    0xB5EA, 0xA5CB, 0x95A8, 0x8589, 0xF56E, 0xE54F, 0xD52C, 0xC50D,
    0x34E2, 0x24C3, 0x14A0, 0x0481, 0x7466, 0x6447, 0x5424, 0x4405,
    0xA7DB, 0xB7FA, 0x8799, 0x97B8, 0xE75F, 0xF77E, 0xC71D, 0xD73C,
    0x26D3, 0x36F2, 0x0691, 0x16B0, 0x6657, 0x7676, 0x4615, 0x5634,
    0xD94C, 0xC96D, 0xF90E, 0xE92F, 0x99C8, 0x89E9, 0xB98A, 0xA9AB,
    0x5844, 0x4865, 0x7806, 0x6827, 0x18C0, 0x08E1, 0x3882, 0x28A3,
    0xCB7D, 0xDB5C, 0xEB3F, 0xFB1E, 0x8BF9, 0x9BD8, 0xABBB, 0xBB9A,
    0x4A75, 0x5A54, 0x6A37, 0x7A16, 0x0AF1, 0x1AD0, 0x2AB3, 0x3A92,
    0xFD2E, 0xED0F, 0xDD6C, 0xCD4D, 0xBDAA, 0xAD8B, 0x9DE8, 0x8DC9,
    0x7C26, 0x6C07, 0x5C64, 0x4C45, 0x3CA2, 0x2C83, 0x1CE0, 0x0CC1,
    0xEF1F, 0xFF3E, 0xCF5D, 0xDF7C, 0xAF9B, 0xBFBA, 0x8FD9, 0x9FF8,
    0x6E17, 0x7E36, 0x4E55, 0x5E74, 0x2E93, 0x3EB2, 0x0ED1, 0x1EF0,
]


def crc16(data):
    crc = 0
    for d in data:
        crc = CRC_TABLE[((crc >> 8) ^ d) & 0xFF] ^ (crc << 8)
    return crc & 0xFFFF


def make_frame(cmd, payload):
    body = bytes([cmd]) + payload
    return bytes([len(payload)]) + crc16(body).to_bytes(2, "big") + body


class Uploader:
    def __init__(self, verbose=True):
        self.j = XVC()
        self.j.select()
        self.verbose = verbose

    def _read_reply(self, timeout=5.0):
        return self.j.read_byte(timeout=timeout)

    def _drain(self, quiet=0.4):
        last = time.time()
        while time.time() - last < quiet:
            if self.j.read_byte(timeout=0.05) is not None:
                last = time.time()

    def wait_prompt(self, timeout=30.0):
        """Get the console to a known prompt.

        The prompt is printed once, so when it was consumed by an earlier read
        there is nothing to wait for; a bare carriage return makes the console
        print a fresh one.
        """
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

    def start_session(self, attempts=4):
        """Enter serial boot, retrying until the device asks for a transfer.

        A stray byte in the console line makes the BIOS answer "Command not
        found", and the request it prints during its own boot looks identical to
        a fresh one, so the echo is checked and the whole sequence retried.
        """
        for attempt in range(attempts):
            if not self.wait_prompt(90):
                if self.verbose:
                    print("  no console prompt", file=sys.stderr)
                continue
            # The console keeps printing for a moment after its prompt; sending
            # into that window loses the first characters and it answers
            # "Command not found", so settle first.
            self._drain(0.6)
            self.j.burst(b"\r", size=1)          # drop any half-typed line
            time.sleep(0.4)
            self._drain(0.5)
            for b in b"serialboot\r":
                self.j.burst(bytes([b]))
                time.sleep(0.04)

            buf = bytearray()
            t0 = time.time()
            while time.time() - t0 < 4.0:
                b = self.j.read_byte(timeout=0.1)
                if b is None:
                    continue
                buf.append(b)
                if buf.endswith(MAGIC_REQ):
                    self.j.burst(SFL_MAGIC_ACK, size=7)
                    time.sleep(0.15)
                    self._drain(0.3)
                    return True
                if b"Command not found" in buf:
                    break
            if self.verbose:
                print("  session attempt %d: %r" % (attempt + 1, bytes(buf[-60:])),
                      file=sys.stderr)
        return False

    def _send_one(self, frame, retries, payload_len):
        """Send a frame, retrying while the device rejects it.

        A LOAD frame is idempotent (same bytes to the same address), so a frame
        that fails its CRC can simply be resent; the device answers 'C' and stays
        in its receive loop.
        """
        for attempt in range(retries):
            self.j.burst(frame, size=30)
            verdict = None
            t0 = time.time()
            while time.time() - t0 < 2.0:
                r = self._read_reply(timeout=0.1)
                if r is None:
                    continue
                if r == ACK_OK:
                    return True
                if r == ord("C"):
                    verdict = "crc"
                    break
                if r == ord("U"):
                    verdict = "unknown"
                    break
                # 'E': the device timed out waiting for a frame - not ours.
            if self.verbose and verdict:
                print("    retry %d/%d (%s)" % (attempt + 1, retries, verdict),
                      file=sys.stderr)
            time.sleep(0.02)
        return False

    def send_chunk(self, data, address, payload=251, retries=6):
        for i in range(0, len(data), payload):
            block = data[i:i + payload]
            frame = make_frame(CMD_LOAD, (address + i).to_bytes(4, "big") + block)
            if not self._send_one(frame, retries, len(block)):
                print("  frame at +%#x failed after %d tries" % (i, retries),
                      file=sys.stderr)
                return False
        return True

    def abort_session(self):
        self.j.burst(make_frame(CMD_ABORT, b""), size=8)
        reply = self._read_reply(timeout=3.0)
        return reply == ACK_OK


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("file")
    ap.add_argument("address")
    ap.add_argument("--chunk", type=int, default=1024 * 1024)
    ap.add_argument("--retries", type=int, default=3)
    ap.add_argument("--payload", type=int, default=128,
                    help="data bytes per SFL frame")
    ap.add_argument("--frame-retries", type=int, default=6)
    args = ap.parse_args()

    data = open(args.file, "rb").read()
    base = int(args.address, 16)
    total = len(data)
    print("# %s: %d bytes -> 0x%08X, %d chunk(s) of %d"
          % (args.file, total, base, (total + args.chunk - 1) // args.chunk, args.chunk))

    up = Uploader()
    t_all = time.time()
    done = 0
    for off in range(0, total, args.chunk):
        block = data[off:off + args.chunk]
        for attempt in range(1, args.retries + 1):
            try:
                if not up.start_session():
                    raise RuntimeError("device did not request a serial boot")
                if not up.send_chunk(block, base + off,
                                     payload=args.payload,
                                     retries=args.frame_retries):
                    raise RuntimeError("chunk rejected")
                up.abort_session()
                break
            except (RuntimeError, XVCStalled) as e:
                print("  chunk @%#x attempt %d failed: %s" % (off, attempt, e), file=sys.stderr)
                if attempt == args.retries:
                    print("# giving up at %#x" % off, file=sys.stderr)
                    return 1
                time.sleep(0.5)
                try:
                    up.j.reconnect()
                    up.j.select()
                except OSError:
                    pass
        done += len(block)
        rate = done / max(1e-6, time.time() - t_all) / 1024
        print("  %6.1f%%  %7.1f/%d KiB  %5.1f KiB/s" % (100.0 * done / total, done / 1024, total / 1024, rate), flush=True)
    print("# done in %.0f s" % (time.time() - t_all))
    return 0


if __name__ == "__main__":
    sys.exit(main())
