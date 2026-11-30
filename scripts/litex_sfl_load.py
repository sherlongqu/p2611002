#!/usr/bin/env python3
"""SFL (Serial Flash Loader) boot over the JTAG console.

Mirrors litex_term's serial boot: the BIOS prints a magic request when it enters
`serialboot`, the host acknowledges, then streams LOAD frames and finally a JUMP.

Frame layout (from litex's sfl.h / litex_term):
    [payload_len][crc16_hi][crc16_lo][cmd][payload...]
    crc16 covers cmd+payload, CCITT (poly 0x1021, init 0), big-endian on the wire
    LOAD payload = 4-byte big-endian address + data
    JUMP payload = 4-byte big-endian address

Unlike litex_term this drives our JtagConsole byte pipe instead of a serial port.

usage:
    python scripts/litex_sfl_load.py --map Image=0x40200000 \\
        --map opensbi.bin=0x40000000 --map rv32.dtb=0x40ef0000 \\
        --map rootfs.cpio.gz=0x41000000 --jump 0x40000000
"""
import argparse
import os
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from litex_jtag_console import XVC, USER  # noqa: E402

SFL_MAGIC_REQ = b"sL5DdSMmkekro\n"
SFL_MAGIC_ACK = b"z6IHG7cYDID6o\n"
SFL_CMD_LOAD = 0x01
SFL_CMD_JUMP = 0x02
MAX_PAYLOAD = 255
DATA_PER_FRAME = MAX_PAYLOAD - 4  # overridden by --chunk

ACK_OK = ord("K")
ACK_CRC = ord("C")
ACK_UNKNOWN = ord("U")
ACK_ERROR = ord("E")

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


class SFL:
    def __init__(self, j, verbose=True):
        self.j = j
        self.verbose = verbose

    # --- console byte pipe -------------------------------------------------
    def push(self, data, pace=0.001):
        # 30 bytes ride on one 256-bit scan; pace them so the UART receive FIFO
        # (16 deep) never gets ahead of the firmware.
        for i in range(0, len(data), 30):
            self.j.burst(data[i:i + 30])
            if pace:
                time.sleep(pace)

    def read_byte(self, timeout=2.0):
        t0 = time.time()
        while time.time() - t0 < timeout:
            st = self.j.status()
            if (st >> 8) & 1:
                self.j.consume()
                return st & 0xFF
        return None

    def drain(self, seconds=1.0):
        out = bytearray()
        t_end = time.time() + seconds
        while time.time() < t_end:
            b = self.read_byte(timeout=0.05)
            if b is None:
                continue
            out.append(b)
        return bytes(out)

    # --- protocol ----------------------------------------------------------
    def wait_magic(self, timeout=10.0):
        """Wait for the BIOS's SFL request, echoing text until it shows up."""
        buf = bytearray()
        t0 = time.time()
        while time.time() - t0 < timeout:
            b = self.read_byte(timeout=0.2)
            if b is None:
                continue
            buf.append(b)
            if buf.endswith(SFL_MAGIC_REQ):
                return True
            if len(buf) > 4096:
                del buf[:2048]
        if self.verbose:
            print("# boot text: %r" % bytes(buf[-200:]))
        return False

    def send_frame(self, cmd, payload, expect_ack=True, timeout=5.0):
        self.push(make_frame(cmd, payload))
        if not expect_ack:
            return True
        ack = self.read_byte(timeout)
        if ack is None:
            print("# no ack", file=sys.stderr)
            return False
        if ack != ACK_OK:
            print("# ack 0x%02X (%r)" % (ack, chr(ack)), file=sys.stderr)
            return False
        return True

    def upload(self, path, address, chunk=DATA_PER_FRAME):
        size = os.path.getsize(path)
        per_frame = chunk
        sent = 0
        t0 = time.time()
        with open(path, "rb") as f:
            while True:
                chunk = f.read(per_frame)
                if not chunk:
                    break
                payload = address.to_bytes(4, "big") + chunk
                if not self.send_frame(SFL_CMD_LOAD, payload):
                    return False
                sent += len(chunk)
                address += len(chunk)
                if self.verbose and (sent % (64 * 1024) < per_frame or sent == size):
                    rate = sent / max(1e-6, time.time() - t0) / 1024
                    print("  %-20s %6.1f%%  %7.1f KiB/s" %
                          (os.path.basename(path), 100.0 * sent / size, rate), flush=True)
        return True

    def jump(self, address):
        return self.send_frame(SFL_CMD_JUMP, address.to_bytes(4, "big"))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=2542)
    ap.add_argument("--map", action="append", default=[], metavar="FILE=ADDR",
                    help="image and load address, in load order")
    ap.add_argument("--jump", default=None, help="entry address (default: last image)")
    ap.add_argument("--chunk", type=int, default=DATA_PER_FRAME,
                    help="data bytes per SFL frame (default 251)")
    ap.add_argument("--no-jump", action="store_true")
    ap.add_argument("--start", action="store_true",
                    help="send the 'serialboot' command to the BIOS first")
    args = ap.parse_args()

    if not args.map:
        sys.exit("no --map given")

    images = []
    for spec in args.map:
        name, _, addr = spec.partition("=")
        images.append((name, int(addr, 16)))
    jump = int(args.jump, 16) if args.jump else images[-1][1]

    j = XVC(args.host, args.port)
    print("# bridge: %s" % j.info)
    sfl = SFL(j)

    # The BIOS runs serialboot once at power-on and its old magic request may
    # still sit in the buffer; flush before asking for a fresh one, otherwise we
    # acknowledge a stale request and the real one times out.
    print("# flushing pending console output")
    while j.read_byte(timeout=0.2) is not None:
        pass

    if args.start:
        # One byte per scan: a whole-command burst sent while the BIOS is still
        # printing loses its first characters in the console line editor.
        print("# sending 'serialboot' to the BIOS")
        for b in b"serialboot\r":
            j.burst(bytes([b]))
            time.sleep(0.05)
        time.sleep(0.3)

    print("# waiting for the SFL request ...")
    if not sfl.wait_magic(timeout=15.0):
        sys.exit("# device did not ask for a serial boot")

    sfl.push(SFL_MAGIC_ACK)
    print("# acknowledged, uploading")

    for name, addr in images:
        print("# %s -> 0x%08X (%d bytes)" % (name, addr, os.path.getsize(name)))
        if not sfl.upload(name, addr, chunk=args.chunk):
            sys.exit("# upload failed")

    if args.no_jump:
        print("# --no-jump: leaving the device at the serial boot prompt")
        return 0

    print("# jumping to 0x%08X" % jump)
    if not sfl.jump(jump):
        sys.exit("# jump failed")

    print("# running - console follows")
    try:
        deadline = time.time() + 60
        while time.time() < deadline:
            b = sfl.read_byte(timeout=1.0)
            if b is not None:
                sys.stdout.write(chr(b) if 32 <= b < 127 or b in (10, 13) else ".")
                sys.stdout.flush()
    except KeyboardInterrupt:
        pass
    print("")
    return 0


if __name__ == "__main__":
    sys.exit(main())
