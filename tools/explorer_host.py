#!/usr/bin/env python3
"""Keyboard nav + auto framebuffer dump over UART (Tang Nano 20K).

Owns the serial port (do not run make serial at the same time).

Every nav key is sent to the FPGA, then after a settle wait the host dumps
the framebuffer to captures/live.png (overwritten). Optional --archive keeps
timestamped copies too.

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
# ~1 s payload + margin for FPGA settle / USB buffering
DUMP_TIMEOUT_S = 30.0
DEFAULT_SETTLE_S = 2.5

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


def dump_frame(ser: serial.Serial) -> bytes:
    ser.reset_input_buffer()
    ser.write(b"p")
    ser.flush()
    deadline = time.monotonic() + DUMP_TIMEOUT_S
    buf = bytearray()
    t0 = time.monotonic()
    while len(buf) < FRAME_BYTES:
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise TimeoutError(f"dump timeout ({len(buf)}/{FRAME_BYTES} bytes)")
        ser.timeout = min(0.25, remaining)
        chunk = ser.read(min(8192, FRAME_BYTES - len(buf)))
        if chunk:
            buf.extend(chunk)
    print(f"  dump ok in {time.monotonic() - t0:.2f}s", flush=True)
    return bytes(buf)


def save_dump(ser: serial.Serial, outdir: Path, archive: bool) -> Path | None:
    print("dumping…", flush=True)
    try:
        raw = dump_frame(ser)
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


def settle_and_dump(ser: serial.Serial, outdir: Path, settle_s: float, archive: bool) -> None:
    if settle_s > 0:
        print(f"settling {settle_s:.1f}s…", flush=True)
        time.sleep(settle_s)
    save_dump(ser, outdir, archive)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--port", default="/dev/ttyUSB1")
    ap.add_argument("--baud", type=int, default=BAUD)
    ap.add_argument("--outdir", type=Path, default=Path("captures"))
    ap.add_argument(
        "--settle",
        type=float,
        default=DEFAULT_SETTLE_S,
        help="seconds to wait after nav before dump (FPGA rescan)",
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
        f"each nav key → settle {args.settle:.1f}s → {args.outdir / 'live.png'}",
        flush=True,
    )

    ser = serial.Serial(args.port, args.baud, timeout=0.05)
    fd = sys.stdin.fileno()
    old = termios.tcgetattr(fd)
    try:
        tty.setcbreak(fd)
        if not args.no_initial:
            settle_and_dump(ser, args.outdir, args.settle, args.archive)
        while True:
            ch = sys.stdin.read(1)
            if not ch:
                continue
            if ch == "\x03":  # Ctrl+C
                break
            if ch in ("p", "P"):
                save_dump(ser, args.outdir, args.archive)
                continue
            # ESC [ arrows → pass through so FPGA CSI parser sees them
            if ch == "\x1b":
                rest = sys.stdin.read(2)
                ser.write((ch + rest).encode("latin1"))
                ser.flush()
                settle_and_dump(ser, args.outdir, args.settle, args.archive)
                continue
            if ch in NAV_CHARS:
                ser.write(ch.encode("latin1"))
                ser.flush()
                settle_and_dump(ser, args.outdir, args.settle, args.archive)
                continue
            # ignore other keys
    finally:
        termios.tcsetattr(fd, termios.TCSADRAIN, old)
        ser.close()
        print("bye")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
