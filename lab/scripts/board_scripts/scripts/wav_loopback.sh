#!/bin/bash
# Play -i while recording -o (round-trip DAC->ADC testing), auto-detecting
# the current UIO device numbers first -- see wav_play.sh's header for why
# this matters on this shared board.
#
# Usage: scripts/wav_loopback.sh -i input.wav -o output [-B 16|24] [-T tail-ms]
#   Writes <output>_left.wav and <output>_right.wav.
set -e
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
eval "$("$DIR/scripts/find_uio.sh")"
sudo "$DIR/kr260_anc_tool" wav-loopback -r "$REG_UIO" -u "$DMA_UIO" "$@"
