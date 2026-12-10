#!/bin/bash
# Serial terminal to navigate Mandelbrot Explorer (115200 8N1)
# Usage: ./tools/uart_nav.sh [/dev/ttyUSBx]
# On Tang Nano 20K the BL616 UART is usually /dev/ttyUSB1 (FTDI B)

set -euo pipefail

PORT=${1:-/dev/ttyUSB1}
BAUD=115200

if [[ ! -e "$PORT" ]]; then
	echo "port $PORT does not exist. detected ports:" >&2
	ls -l /dev/ttyUSB* /dev/ttyACM* 2>/dev/null || true
	exit 1
fi

if [[ ! -r "$PORT" || ! -w "$PORT" ]]; then
	echo "no permission on $PORT ($(ls -l "$PORT"))" >&2
	echo "you need to be in the dialout group. run once:" >&2
	echo "  ./tools/setup_fpga_access.sh" >&2
	echo "then log out and back in, or for now:" >&2
	echo "  sudo screen $PORT $BAUD" >&2
	exit 1
fi

if [[ ! -t 0 || ! -t 1 ]]; then
	echo "interactive terminal required (run from your shell)." >&2
	exit 1
fi

cat <<EOF
port: $PORT @ $BAUD
commands:
  w/a/s/d or arrows  pan
  e / + / =          zoom in
  q / - / _          zoom out
  r                  reset (center, zoom 0)
  Ctrl+A K  (or Ctrl+A X)  exit screen
EOF

# clocal: ignore DCD (FTDI without carrier makes screen exit with "terminating")
# if it still fails after sudo screen: sudo rm -f /var/lock/LCK*ttyUSB* /run/lock/LCK*ttyUSB*
stty -F "$PORT" "$BAUD" cs8 -cstopb -parenb clocal cread raw -echo || true
exec screen "$PORT" "$BAUD"
