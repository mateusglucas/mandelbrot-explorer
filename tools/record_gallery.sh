#!/usr/bin/env bash
# Capture a gallery of zoom GIFs from the real board (main branch build, 320x240).
# Needs access to the serial port (run with sudo, or after tools/setup_fpga_access.sh).
#
#   sudo tools/record_gallery.sh [PORT]
#
# Output: scratch/gallery/gallery_<name>.gif (one per target), zoom 0..16.

set -euo pipefail

PORT="${1:-/dev/ttyUSB1}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PY="$ROOT/.venv/bin/python"
OUT="$ROOT/scratch/gallery"
MAX_ZOOM=12

mkdir -p "$OUT"

# name  re  im   (new candidates; old captures stay in gallery/ untouched)
TARGETS=(
  "cand_m1781 -1.781112019099124 -0.0000136376471796"
  "cand_p1 0.4245124140026012 -0.2075295589317497"
  "cand_p2 0.018879985495961128 -0.6582934744125648"
  "cand_c0 -0.05 0.6805"
)

for entry in "${TARGETS[@]}"; do
  read -r name re im <<<"$entry"
  out="$OUT/gallery_${name}.gif"
  if [[ -f "$out" ]]; then
    echo "== $name (already exists, skipping)"
    continue
  fi
  echo "== $name  target=($re, $im)"
  "$PY" "$ROOT/tools/record_gif.py" \
    --port "$PORT" \
    --target "$re" "$im" \
    --max-zoom "$MAX_ZOOM" \
    --frame-ms 750 \
    --hold-ms 2500 \
    --out "$out"
done

echo "done: $(ls "$OUT" | wc -l) files in scratch/gallery"
