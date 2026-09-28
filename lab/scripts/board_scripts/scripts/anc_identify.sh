#!/bin/bash
# Run online secondary-path identification and save the learned shat.
# No external stimulus needed -- the core generates its own internal
# pseudo-random probe signal and plays it out the DAC while listening on
# the error mic. See LAB_GUIDE.md section 4. Re-run this whenever the
# physical setup changes (mic/speaker moved, different room) -- shat is a
# model of that specific acoustic path and goes stale once the geometry
# changes.
#
# Usage: scripts/anc_identify.sh [seconds] [output.hex]
#   seconds     duration, default 30
#   output.hex  default: shat/shat_<timestamp>.hex (also copied to
#               shat/latest.hex, which scripts/anc_live.sh uses by default)
set -e
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
eval "$("$DIR/scripts/find_uio.sh")"
mkdir -p "$DIR/shat"

T="${1:-30}"
TS=$(date +%Y%m%d_%H%M%S)
OUT="${2:-$DIR/shat/shat_${TS}.hex}"

echo "Running identify for ${T}s -- make sure the physical setup (mics,"
echo "speaker, reasonably quiet room) is in place. The DAC will play an"
echo "internal probe signal; that's expected, not a bug."
echo

sudo "$DIR/kr260_anc_tool" identify -t "$T" -o "$OUT" -r "$REG_UIO" -u "$DMA_UIO"

if [ -f "$OUT" ]; then
  cp "$OUT" "$DIR/shat/latest.hex"
  echo
  echo "Saved: $OUT"
  echo "Also updated: $DIR/shat/latest.hex (default for scripts/anc_live.sh)"
else
  echo "ERROR: identify did not produce $OUT" >&2
  exit 1
fi
