#!/usr/bin/env python3
"""Keyboard nav + auto framebuffer dump over UART (Tang Nano 20K).

Owns the serial port (do not run make serial at the same time).

Every nav key is sent to the FPGA; the host then polls 'p' until the UART
parser accepts it (commands stay in reset while sched_valid=1), so there is
no fixed settle sleep — pan returns as soon as the strip is done.

Keys:
  w a s d / arrows  pan
  e + =             zoom in
  q - _             zoom out
  r                 reset view
  p                 dump now (no nav)
  Ctrl+C            quit

Usage:
  uv run python tools/explorer_host.py
  sudo .venv/bin/python tools/explorer_host.py --port /dev/ttyUSB1
"""

from __future__ import annotations

import argparse
import sys
import termios
import time
import tty
from datetime import datetime
from pathlib import Path

import serial
from PIL import Image

RES_H = 320
RES_V = 240
FRAME_BYTES = RES_H * RES_V
BAUD = 1_000_000
DUMP_TIMEOUT_S = 30.0
# Let the scheduler assert valid after a nav pulse before the first 'p',
# otherwise we can dump the previous frame.
NAV_ARM_S = 0.05
POLL_S = 0.05

# Same stops as src/video/palette.vhd (step=8); iter 255 → black
_POS = (0, 41, 108, 164, 220, 256)
_R = (0, 32, 237, 255, 0, 0)
_G = (7, 107, 255, 170, 2, 7)
_B = (100, 203, 255, 0, 0, 100)

NAV_CHARS = set("wasdWASDeEqQ-+_rR")


def build_palette(step: int = 8) -> list[tuple[int, int, int]]:
    table: list[tuple[int, int, int]] = []
    for i in range(256):
        phase = (i * step) % 256
        k = 0
        for j in range(5):
            if phase >= _POS[j]:
                k = j
        span = _POS[k + 1] - _POS[k]
        t = phase - _POS[k]
        rr = _R[k] + ((_R[k + 1] - _R[k]) * t) // span
        gg = _G[k] + ((_G[k + 1] - _G[k]) * t) // span
        bb = _B[k] + ((_B[k + 1] - _B[k]) * t) // span
        table.append((rr, gg, bb))
    table[255] = (0, 0, 0)
    return table


PALETTE = build_palette()


def iters_to_rgb(raw: bytes) -> bytes:
    if len(raw) != FRAME_BYTES:
        raise ValueError(f"expected {FRAME_BYTES} bytes, got {len(raw)}")
    out = bytearray(FRAME_BYTES * 3)
    j = 0
    for v in raw:
        r, g, b = PALETTE[v]
        out[j] = r
        out[j + 1] = g
        out[j + 2] = b
        j += 3
    return bytes(out)


def write_png(path: Path, raw: bytes) -> None:
    rgb = iters_to_rgb(raw)
    Image.frombytes("RGB", (RES_H, RES_V), rgb).save(path)


def _read_frame(ser: serial.Serial, buf: bytearray, deadline: float) -> bytes:
    while len(buf) < FRAME_BYTES:
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise TimeoutError(f"dump timeout ({len(buf)}/{FRAME_BYTES} bytes)")
        ser.timeout = min(0.25, remaining)
        chunk = ser.read(min(8192, FRAME_BYTES - len(buf)))
        if chunk:
            buf.extend(chunk)
    return bytes(buf)


def dump_frame(ser: serial.Serial) -> bytes:
    """Fire one 'p' and read a full frame (FPGA must already be idle)."""
    ser.reset_input_buffer()
    ser.write(b"p")
    ser.flush()
    deadline = time.monotonic() + DUMP_TIMEOUT_S
    t0 = time.monotonic()
    raw = _read_frame(ser, bytearray(), deadline)
    print(f"  dump ok in {time.monotonic() - t0:.2f}s", flush=True)
    return raw


def dump_frame_when_ready(ser: serial.Serial, arm_s: float = NAV_ARM_S) -> bytes:
    """After nav: poll 'p' until the FPGA accepts it (scan finished)."""
    if arm_s > 0:
        time.sleep(arm_s)
    deadline = time.monotonic() + DUMP_TIMEOUT_S
    t0 = time.monotonic()
    buf = bytearray()
    while True:
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise TimeoutError("FPGA never ready for dump (sched still busy?)")
        ser.reset_input_buffer()
        ser.write(b"p")
        ser.flush()
        ser.timeout = min(POLL_S, remaining)
        first = ser.read(1)
        if first:
            buf.extend(first)
            break
    raw = _read_frame(ser, buf, deadline)
    print(f"  ready+dump in {time.monotonic() - t0:.2f}s", flush=True)
    return raw


def save_dump(
    ser: serial.Serial,
    outdir: Path,
    archive: bool,
    *,
    wait_ready: bool,
    arm_s: float,
) -> Path | None:
    print("dumping…", flush=True)
    try:
        raw = dump_frame_when_ready(ser, arm_s) if wait_ready else dump_frame(ser)
    except TimeoutError as e:
        print(f"error: {e}", file=sys.stderr)
        return None
    live = outdir / "live.png"
    write_png(live, raw)
    print(f"saved {live}", flush=True)
    if archive:
        name = datetime.now().strftime("frame_%Y%m%d_%H%M%S.png")
        path = outdir / name
        write_png(path, raw)
        print(f"saved {path}", flush=True)
    return live


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--port", default="/dev/ttyUSB1")
    ap.add_argument("--baud", type=int, default=BAUD)
    ap.add_argument("--outdir", type=Path, default=Path("captures"))
    ap.add_argument(
        "--arm",
        type=float,
        default=NAV_ARM_S,
        help="seconds after nav before first poll (avoid dumping the old frame)",
    )
    ap.add_argument(
        "--archive",
        action="store_true",
        help="also keep timestamped frame_*.png copies",
    )
    ap.add_argument(
        "--no-initial",
        action="store_true",
        help="skip the dump on startup",
    )
    args = ap.parse_args()

    args.outdir.mkdir(parents=True, exist_ok=True)

    print(f"opening {args.port} @ {args.baud}")
    print(
        "nav: wasd/arrows  zoom: e/q  reset: r  dump: p  quit: Ctrl+C\n"
        f"each nav key → poll until ready → {args.outdir / 'live.png'}",
        flush=True,
    )

    ser = serial.Serial(args.port, args.baud, timeout=0.05)
    fd = sys.stdin.fileno()
    old = termios.tcgetattr(fd)
    try:
        tty.setcbreak(fd)
        if not args.no_initial:
            save_dump(ser, args.outdir, args.archive, wait_ready=True, arm_s=args.arm)
        while True:
            ch = sys.stdin.read(1)
            if not ch:
                continue
            if ch == "\x03":  # Ctrl+C
                break
            if ch in ("p", "P"):
                save_dump(ser, args.outdir, args.archive, wait_ready=False, arm_s=0.0)
                continue
            if ch == "\x1b":
                rest = sys.stdin.read(2)
                ser.write((ch + rest).encode("latin1"))
                ser.flush()
                save_dump(ser, args.outdir, args.archive, wait_ready=True, arm_s=args.arm)
                continue
            if ch in NAV_CHARS:
                ser.write(ch.encode("latin1"))
                ser.flush()
                save_dump(ser, args.outdir, args.archive, wait_ready=True, arm_s=args.arm)
                continue
    finally:
        termios.tcsetattr(fd, termios.TCSADRAIN, old)
        ser.close()
        print("bye")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
