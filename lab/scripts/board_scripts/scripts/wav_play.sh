#!/bin/bash
# Play a WAV file, auto-detecting the current UIO device numbers first --
# these shift depending on load order / other apps on this shared board
# (see RUNBOOK.md section 7), which is the usual cause of a stale "-r"/"-u"
# producing bogus status (including a spurious "audio clock did not lock").
# Re-detects fresh on every run, so it's safe right after a reload or on a
# board whose numbering has changed since your last command.
#
# Usage: scripts/wav_play.sh -i input.wav [-V volume-percent] [-w dma-timeout-ms]
set -e
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
eval "$("$DIR/scripts/find_uio.sh")"
sudo "$DIR/kr260_anc_tool" play -r "$REG_UIO" -u "$DMA_UIO" "$@"
