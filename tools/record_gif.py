#!/usr/bin/env python3
"""Record a zoom toward a target as a GIF from real FPGA framebuffer dumps.

Starts at reset (center 0, zoom 0). At each zoom level it pans the center
toward the target with the same step the FPGA uses (DELTA0 / 2^zoom), then
zooms in once. After every nav step it waits for the scheduler to finish
and dumps the framebuffer over UART, so each GIF frame is what the board
actually computed.

Usage:
  uv run python tools/record_gif.py --port /dev/ttyUSB1
  uv run python tools/record_gif.py --target -0.745 0.113 --max-zoom 10 \
      --out scratch/seahorse.gif

Close `make serial` / explorer_host.py before running (single serial owner).
"""

from __future__ import annotations

import argparse
import sys
import time
from pathlib import Path

import serial
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
from explorer_host import (  # noqa: E402
    BAUD,
    NAV_ARM_S,
    RES_H,
    RES_V,
    dump_frame_when_ready,
    iters_to_rgb,
)

RATIO = 0x03400000 / (1 << 32)  # config.vhd ratio_c at zoom 0 (320x240)
DELTA0 = 8 * RATIO  # pan step at zoom 0 (8 px)
# commands stays in reset while sched_valid=1 (main.vhd), so any key sent
# during a scan is dropped. Worst case at 135 MHz, 320x240, max_iter=255:
# full frame (r/e/q) ~145 ms, pan strip (wasd) ~5 ms.
FULL_SCAN_GAP_S = 0.35
PAN_GAP_S = 0.03


def send(ser: serial.Serial, keys: str) -> None:
    for ch in keys:
        ser.write(ch.encode("latin1"))
        ser.flush()
        time.sleep(FULL_SCAN_GAP_S if ch in "rReEqQ+-_" else PAN_GAP_S)


def pan_keys(delta: float, step: float) -> str:
    n = round(delta / step)
    if n >= 0:
        return "d" * n
    return "a" * (-n)


def pan_keys_y(delta: float, step: float) -> str:
    # commands.vhd: s = inc_y (+step), w = dec_y (-step)
    n = round(delta / step)
    if n >= 0:
        return "s" * n
    return "w" * (-n)


def capture(ser: serial.Serial, arm_s: float, retries: int = 3) -> Image.Image:
    for attempt in range(1, retries + 1):
        try:
            raw = dump_frame_when_ready(ser, arm_s if attempt == 1 else 0.0)
            rgb = iters_to_rgb(raw)
            return Image.frombytes("RGB", (RES_H, RES_V), rgb)
        except TimeoutError as e:
            if attempt == retries:
                raise
            print(f"  {e}; retrying ({attempt}/{retries - 1})...", flush=True)
            time.sleep(1.0)
            ser.reset_input_buffer()
    raise AssertionError("unreachable")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--port", default="/dev/ttyUSB1")
    ap.add_argument("--baud", type=int, default=BAUD)
    ap.add_argument(
        "--target",
        type=float,
        nargs=2,
        metavar=("CX", "CY"),
        default=(-0.745, 0.113),  # Seahorse Valley
        help="complex center to zoom toward",
    )
    ap.add_argument("--max-zoom", type=int, default=10)
    ap.add_argument("--out", type=Path, default=Path("scratch/zoom.gif"))
    ap.add_argument("--frame-ms", type=int, default=400)
    ap.add_argument("--hold-ms", type=int, default=1500, help="pause on last frame")
    ap.add_argument("--arm", type=float, default=NAV_ARM_S)
    ap.add_argument(
        "--pngs",
        type=Path,
        default=None,
        help="also save each frame as zoomNN.png into this dir",
    )
    args = ap.parse_args()

    tx, ty = args.target
    args.out.parent.mkdir(parents=True, exist_ok=True)
    if args.pngs:
        args.pngs.mkdir(parents=True, exist_ok=True)

    ser = serial.Serial(args.port, args.baud, timeout=0.05)
    frames: list[Image.Image] = []
    try:
        send(ser, "r")
        cx, cy, zoom = 0.0, 0.0, 0
        print(f"reset; target=({tx}, {ty}) max_zoom={args.max_zoom}", flush=True)

        while True:
            step = DELTA0 / (2**zoom)
            keys = pan_keys(tx - cx, step) + pan_keys_y(ty - cy, step)
            cx += round((tx - cx) / step) * step
            cy += round((ty - cy) / step) * step
            if keys:
                print(f"zoom {zoom}: pan {keys!r}", flush=True)
                send(ser, keys)
            img = capture(ser, args.arm)
            frames.append(img)
            print(f"  frame {len(frames) - 1} (zoom {zoom}) captured", flush=True)
            if args.pngs:
                img.save(args.pngs / f"zoom{zoom:02d}.png")

            if zoom >= args.max_zoom:
                break
            send(ser, "e")
            zoom += 1
    finally:
        ser.close()

    durations = [args.frame_ms] * len(frames)
    durations[-1] = args.hold_ms
    frames[0].save(
        args.out,
        save_all=True,
        append_images=frames[1:],
        duration=durations,
        loop=0,
    )
    print(f"saved {args.out} ({len(frames)} frames)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
