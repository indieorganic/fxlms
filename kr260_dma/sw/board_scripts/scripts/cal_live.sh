#!/bin/bash
# Run live FxLMS ANC for the host-injected reference/error calibration
# procedure (LAB_GUIDE.md section 7, step 7) -- auto-detects the current
# UIO device numbers first (see find_uio.sh), like the other scripts in
# this directory. Defaults to the pre-trained shat_final_q23_hex.txt the
# calibration_anc_demo content was validated against in Phase4 -- NOT a
# freshly-identified real-acoustic shat, which would be mismatched to
# injected (rather than real-acoustic) content. For a normal live-mic
# ANC session with your own identified shat, use anc_live.sh instead.
#
# Usage: scripts/cal_live.sh [seconds] [shat.hex] [-- extra tool args...]
#   seconds    duration, default 15
#   shat.hex   default: phase4_data/shat_final_q23_hex.txt
#   extra args passed straight through to 'kr260_anc_tool live', e.g.
#     scripts/cal_live.sh 20 phase4_data/shat_final_q23_hex.txt -- -g 6000000 -l 7000000
set -e
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
eval "$("$DIR/scripts/find_uio.sh")"

T="${1:-15}"
SHAT="${2:-$DIR/phase4_data/shat_final_q23_hex.txt}"
if [ "$#" -ge 2 ]; then shift 2; else shift "$#"; fi
[ "$1" = "--" ] && shift

if [ ! -f "$SHAT" ]; then
  echo "ERROR: no shat file at $SHAT -- see LAB_GUIDE.md section 7 (or use" >&2
  echo "scripts/anc_live.sh for a freshly-identified real-acoustic shat instead)." >&2
  exit 1
fi

echo "Running live ANC for ${T}s using $SHAT (calibration/injected-signal test) ..."
sudo "$DIR/kr260_anc_tool" live -t "$T" -s "$SHAT" -r "$REG_UIO" -u "$DMA_UIO" "$@"
