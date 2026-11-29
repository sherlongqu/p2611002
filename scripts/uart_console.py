#!/usr/bin/env python3
"""Capture the SoC UART console from the CH347's CDC-ACM port.

The SoC UART is pinned to L22 (uart_tx) / L23 (uart_rx) on the 120-pin
connector, so the CH347's UART has to be wired to those two balls before this
shows anything.  Note the crossover: FPGA uart_tx -> CH347 RX, FPGA uart_rx ->
CH347 TX, plus a common ground.

usage:
    python3 scripts/uart_console.py                 # /dev/ttyACM0, 115200, 10 s
    python3 scripts/uart_console.py --timeout 0     # run until Ctrl-C
    python3 scripts/uart_console.py --dev /dev/ttyACM1 --baud 115200
"""
import os
import select
import sys
import termios
import time
import tty

DEV = "/dev/ttyACM0"
BAUD = 115200
TIMEOUT = 10.0

BAUD_MAP = {
    9600: termios.B9600, 19200: termios.B19200, 38400: termios.B38400,
    57600: termios.B57600, 115200: termios.B115200, 230400: termios.B230400,
    921600: termios.B921600,
}


def main():
    global DEV, BAUD, TIMEOUT
    args = sys.argv[1:]
    i = 0
    while i < len(args):
        if args[i] == "--dev":
            i += 1
            DEV = args[i]
        elif args[i] == "--baud":
            i += 1
            BAUD = int(args[i])
        elif args[i] == "--timeout":
            i += 1
            TIMEOUT = float(args[i])
        i += 1

    if BAUD not in BAUD_MAP:
        sys.exit("unsupported baud rate %d" % BAUD)
    if not os.path.exists(DEV):
        sys.exit("%s does not exist - is the CH347 plugged in?" % DEV)

    fd = os.open(DEV, os.O_RDONLY | os.O_NOCTTY)
    try:
        tty.setraw(fd)
        attrs = termios.tcgetattr(fd)
        attrs[4] = BAUD_MAP[BAUD]
        attrs[5] = BAUD_MAP[BAUD]
        termios.tcsetattr(fd, termios.TCSANOW, attrs)
    except Exception:
        os.close(fd)
        raise

    print("# listening on %s @ %d 8N1%s"
          % (DEV, BAUD, "" if TIMEOUT == 0 else ", %.0f s" % TIMEOUT),
          file=sys.stderr)

    start = time.time()
    total = 0
    try:
        while TIMEOUT == 0 or time.time() - start < TIMEOUT:
            r, _, _ = select.select([fd], [], [], 0.5)
            if not r:
                continue
            data = os.read(fd, 4096)
            if not data:
                continue
            total += len(data)
            sys.stdout.write(data.decode("utf-8", errors="replace"))
            sys.stdout.flush()
    except KeyboardInterrupt:
        pass
    finally:
        os.close(fd)

    print("\n# %d bytes received" % total, file=sys.stderr)
    return 0 if total else 1


if __name__ == "__main__":
    sys.exit(main())
