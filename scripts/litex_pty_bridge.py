#!/usr/bin/env python3
"""Expose the JTAG console as a pseudo-terminal (single-threaded).

litex_term's serial boot is the reference SFL implementation, so the pty gives it
a real tty to drive. Two threads sharing one XVC socket caused lock contention
that stalled the transfer long enough for the device to hit its 0.25 s frame
timeout, so this is one loop with select() over the pty:

    * a pending console byte is always drained first (the device blocks writing
      its reply while the UART transmit FIFO is full),
    * then one 30-byte burst goes down if the console's receive side is free,
    * then wait briefly for more pty input.

    python scripts/litex_pty_bridge.py            # prints /dev/pts/N
    litex_term --serial-boot --images boot.json /dev/pts/N
"""
import os
import pty
import select
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from litex_jtag_console import XVC, XVCStalled, BURST_MAX  # noqa: E402


def main():
    j = XVC()
    j.select()
    master, slave = pty.openpty()
    tee_path = os.environ.get("LITEX_PTY_TEE")
    tee = open(tee_path, "wb", buffering=0) if tee_path else None
    print(os.ttyname(slave), flush=True)
    print("# bridge: %s" % j.info, file=sys.stderr)

    pending = bytearray()
    stalls = 0
    try:
        while True:
            try:
                st = j.status_word()
            except XVCStalled:
                # The daemon wedged (it serves one client at a time and does not
                # always notice a dead one). The in-flight frame is lost; the
                # device reports an error and litex_term retries it.
                stalls += 1
                print("# stall %d, link reset" % stalls, file=sys.stderr)
                time.sleep(0.3)
                j.reconnect()
                j.select()
                continue

            if (st >> 8) & 1:                       # device -> host byte
                try:
                    os.write(master, bytes([st & 0xFF]))
                    if tee is not None:
                        tee.write(bytes([st & 0xFF]))
                except OSError:
                    break
                j.consume()
                continue

            if pending and not (st >> 9) & 1:        # host -> device burst
                chunk = bytes(pending[:BURST_MAX])
                del pending[:BURST_MAX]
                try:
                    value = 0xB0 | (len(chunk) << 8)
                    for k, b in enumerate(chunk):
                        value |= b << (16 + 8 * k)
                    j.command(value)
                except XVCStalled:
                    pending[:0] = chunk          # put the bytes back and retry
                continue

            r, _, _ = select.select([master], [], [], 0.004)
            if r:
                try:
                    data = os.read(master, 512)
                except OSError:
                    break
                if not data:
                    break
                pending += data
    except KeyboardInterrupt:
        pass
    finally:
        os.close(master)
    return 0


if __name__ == "__main__":
    sys.exit(main())
