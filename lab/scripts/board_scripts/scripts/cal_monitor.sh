#!/bin/bash
# Watch ADC/DAC peak levels as %FS and dBFS, for the host-injected
# reference/error-mic level-alignment procedure (see LAB_GUIDE.md's
# calibration section) -- reformats kr260_anc_tool status's raw
# adc_peak_q23/dac_peak_q23 (peak |sample| of a signed Q1.23 value, full
# scale = 2^23-1 = 8388607) into a number a human can actually align
# levels against, instead of a raw integer.
#
# Wraps `kr260_anc_tool monitor`, not a bare `status` polling loop: the
# shared I2S front end (and so adc_peak_q23) only comes out of reset
# while something has CW_AUDIO_ENABLE set, and `status` alone never sets
# it (confirmed in kr260_anc_tool.c's cmd_status()) -- a bare `status`
# loop reads 0/-inf dBFS forever regardless of what the host is playing,
# which looks exactly like a wiring problem but isn't one. `monitor`
# enables audio for the duration (DAC stays muted throughout, per its
# own printed message) and disables it again on exit, so this script is
# self-contained -- no need to also have `live`/`loopback` running in
# another terminal just to see a level.
#
# Usage: scripts/cal_monitor.sh [seconds]
set -e
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
eval "$("$DIR/scripts/find_uio.sh")"
T="${1:-10}"
FULL_SCALE=8388607

fmt() {
  awk -v peak="$1" -v full="$FULL_SCALE" 'BEGIN {
    if (peak <= 0) { printf "%d (0.0%% FS, -inf dBFS)", peak; exit }
    pct = 100.0 * peak / full
    db = 20 * log(peak / full) / log(10)
    printf "%d (%.1f%% FS, %.1f dBFS)", peak, pct, db
  }'
}

sudo "$DIR/kr260_anc_tool" monitor -t "$T" -r "$REG_UIO" -u "$DMA_UIO" | while IFS= read -r line; do
  if [[ "$line" == *adc_peak_q23=* ]]; then
    adc="${line#*adc_peak_q23=}"; adc="${adc%% *}"
    dac="${line#*dac_peak_q23=}"; dac="${dac%% *}"
    echo "adc_peak: $(fmt "$adc")   dac_peak: $(fmt "$dac")"
  fi
done
