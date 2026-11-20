#!/usr/bin/env python3
"""Drive the FPGA over UART: navigate to named views and save PNGs.

Assumes reset center (0,0) zoom 0. Pan step at zoom z is DELTA0/2^z
with DELTA0 = 8 * ratio ≈ 0.1 (complex units). View half-width ≈ 1/2^z.
"""

from __future__ import annotations

import argparse
import sys
import time
from dataclasses import dataclass
from pathlib import Path

import serial

# Reuse host palette + dump helpers
sys.path.insert(0, str(Path(__file__).resolve().parent))
from explorer_host import BAUD, dump_frame, write_png  # noqa: E402

RATIO = 0x03333333 / (1 << 32)  # ≈ 4/320
DELTA0 = 8 * RATIO  # pan at zoom 0
DEFAULT_SETTLE_S = 6.0  # wait for framebuffer recompute after nav
KEY_GAP_S = 0.05


@dataclass
class Stop:
    name: str
    # target center (complex) and zoom
    cx: float
    cy: float
    zoom: int


# Interesting spots reachable with zoom ≤ ~12 (max_iter 255 still readable)
STOPS: list[Stop] = [
    Stop("overview", -0.5, 0.0, 1),
    Stop("seahorse_valley", -0.745, 0.113, 5),
    Stop("double_spiral", -0.747, 0.105, 7),
    Stop("elephant_valley", 0.282, 0.01, 5),
    Stop("triple_spiral", -0.088, 0.654, 4),
    Stop("antenna_mini", -1.25, 0.02, 6),
    Stop("feigenbaum_approach", -1.40, 0.0, 5),
]


def send(ser: serial.Serial, keys: str) -> None:
    for ch in keys:
        ser.write(ch.encode("latin1"))
        ser.flush()
        time.sleep(KEY_GAP_S)


def pan_steps(delta: float, step: float) -> int:
    if step <= 0:
        return 0
    return int(round(delta / step))


def path_to(stop: Stop) -> str:
    """Build key sequence from reset (0,0,z=0) → stop (greedy: pan@0, zoom, fine pan)."""
    keys: list[str] = ["r"]
    # coarse pan at zoom 0
    sx = pan_steps(stop.cx, DELTA0)
    sy = pan_steps(stop.cy, DELTA0)
    keys.append("d" * max(sx, 0))
    keys.append("a" * max(-sx, 0))
    keys.append("w" * max(sy, 0))
    keys.append("s" * max(-sy, 0))
    cx = sx * DELTA0
    cy = sy * DELTA0
    # zoom in
    z = 0
    while z < stop.zoom:
        keys.append("e")
        z += 1
    # fine pan at final zoom
    step = DELTA0 / (2**z)
    dx = pan_steps(stop.cx - cx, step)
    dy = pan_steps(stop.cy - cy, step)
    keys.append("d" * max(dx, 0))
    keys.append("a" * max(-dx, 0))
    keys.append("w" * max(dy, 0))
    keys.append("s" * max(-dy, 0))
    return "".join(keys)


def capture(ser: serial.Serial, outdir: Path, stop: Stop, settle_s: float) -> Path:
    seq = path_to(stop)
    print(f"→ {stop.name}: keys={seq!r} (len={len(seq)})", flush=True)
    send(ser, seq)
    print(f"  settling {settle_s:.0f}s…", flush=True)
    time.sleep(settle_s)
    # discard any stray TX (e.g. interrupted dump) before requesting a clean frame
    ser.reset_input_buffer()
    time.sleep(0.2)
    ser.reset_input_buffer()
    print("  dumping…", flush=True)
    raw = dump_frame(ser)
    path = outdir / f"{stop.name}.png"
    write_png(path, raw)
    print(f"  saved {path}", flush=True)
    return path


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--port", default="/dev/ttyUSB1")
    ap.add_argument("--baud", type=int, default=BAUD)
    ap.add_argument("--outdir", type=Path, default=Path("captures/tour"))
    ap.add_argument("--only", nargs="*", help="subset of stop names")
    ap.add_argument("--settle", type=float, default=DEFAULT_SETTLE_S)
    args = ap.parse_args()

    stops = STOPS
    if args.only:
        want = set(args.only)
        stops = [s for s in STOPS if s.name in want]
        missing = want - {s.name for s in stops}
        if missing:
            print(f"unknown stops: {missing}", file=sys.stderr)
            return 1

    args.outdir.mkdir(parents=True, exist_ok=True)
    print(f"open {args.port} @ {args.baud}; {len(stops)} stops → {args.outdir}")
    ser = serial.Serial(args.port, args.baud, timeout=0.05)
    try:
        for stop in stops:
            capture(ser, args.outdir, stop, args.settle)
    finally:
        ser.close()
    print("done")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
