#!/bin/bash
# Watch ADC/DAC peak levels as %FS and dBFS, for the host-injected
# reference/error-mic level-alignment procedure (see LAB_GUIDE.md's
# calibration section) -- reformats kr260_anc_tool status's raw
# adc_peak_q23/dac_peak_q23 (peak |sample| of a signed Q1.23 value, full
# scale = 2^23-1 = 8388607) into a number a human can actually align
# levels against, instead of a raw integer. Does not change mode --
# safe to run alongside a host computer playing a calibration WAV, or
# during `live`.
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

end=$((SECONDS + T))
while [ "$SECONDS" -lt "$end" ]; do
  out=$(sudo "$DIR/kr260_anc_tool" status -r "$REG_UIO" -u "$DMA_UIO")
  adc=$(echo "$out" | grep -o 'adc_peak_q23=[0-9]*' | cut -d= -f2)
  dac=$(echo "$out" | grep -o 'dac_peak_q23=[0-9]*' | cut -d= -f2)
  echo "adc_peak: $(fmt "$adc")   dac_peak: $(fmt "$dac")"
  sleep 1
done
