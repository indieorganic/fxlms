#!/bin/bash
# Run live FxLMS ANC. This drives the real speaker -- expect audible
# antinoise output. See LAB_GUIDE.md section 5.
#
# Usage: scripts/anc_live.sh [seconds] [shat.hex] [-- extra tool args...]
#   seconds    duration, default 15
#   shat.hex   default: shat/latest.hex (from the last scripts/anc_identify.sh)
#   extra args passed straight through to 'kr260_anc_tool live', e.g.
#     scripts/anc_live.sh 20 shat/latest.hex -- -g 6000000 -l 7000000
set -e
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
eval "$("$DIR/scripts/find_uio.sh")"

T="${1:-15}"
SHAT="${2:-$DIR/shat/latest.hex}"
if [ "$#" -ge 2 ]; then shift 2; else shift "$#"; fi
[ "$1" = "--" ] && shift

if [ ! -f "$SHAT" ]; then
  echo "ERROR: no shat file at $SHAT -- run scripts/anc_identify.sh first." >&2
  exit 1
fi

echo "Running live ANC for ${T}s using $SHAT ..."
sudo "$DIR/kr260_anc_tool" live -t "$T" -s "$SHAT" -r "$REG_UIO" -u "$DMA_UIO" "$@"
