#!/bin/bash
# Record a WAV file, auto-detecting the current UIO device numbers first --
# see wav_play.sh's header for why this matters on this shared board.
#
# Usage: scripts/wav_record.sh -o output -n frames [-B 16|24]
#   Writes <output>_left.wav and <output>_right.wav.
set -e
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
eval "$("$DIR/scripts/find_uio.sh")"
sudo "$DIR/kr260_anc_tool" record -r "$REG_UIO" -u "$DMA_UIO" "$@"
