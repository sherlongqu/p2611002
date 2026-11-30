#!/usr/bin/env python3
"""Expose the JTAG console as a pseudo-terminal.

litex_term's serial boot is the reference SFL implementation and handles the
magic/ACK/frame pacing properly; this bridge gives it a real tty so it can be
used unchanged against the board.

    python scripts/litex_pty_bridge.py            # prints /dev/pts/N
    litex_term --serial-boot --json boot.json /dev/pts/N

Keeps running until killed.
"""
import os
import pty
import sys
import threading
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from litex_jtag_console import XVC  # noqa: E402


def main():
    j = XVC("127.0.0.1", 2542)
    j.select()      # keep USER selected; per-scan TAP resets corrupt the stream
    master, slave = pty.openpty()
    print(os.ttyname(slave), flush=True)
    print("# bridge: %s" % j.info, file=sys.stderr)

    stop = threading.Event()

    def pty_to_console():
        while not stop.is_set():
            try:
                data = os.read(master, 64)
            except OSError:
                break
            if not data:
                break
            # One burst at a time: the console holds the bytes until the UART has
            # taken them, and a second burst while it is busy overwrites them.
            j.wait_rx_idle()
            j.burst(data)

    t = threading.Thread(target=pty_to_console, daemon=True)
    t.start()

    try:
        while True:
            st = j.status()
            if (st >> 8) & 1:
                try:
                    os.write(master, bytes([st & 0xFF]))
                except OSError:
                    break
                j.consume()
    except KeyboardInterrupt:
        pass
    finally:
        stop.set()
        os.close(master)
    return 0


if __name__ == "__main__":
    sys.exit(main())
