#!/usr/bin/env bash
set -eo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "${XCELIUM_ENV:-$HOME/xc2403.env}" -64bit
set -u
out="$root/sim/results"
mkdir -p "$out"
cd "$out"
xrun -64bit -sv -top tb_i2s2_axis_engine_48khz \
  "$root/tb/tb_i2s2_axis_engine_48khz.sv" \
  "$root/rtl/i2s2_axis_engine.sv" -l i2s2_48khz.log
rg -q '^PHASE5_I2S2_ENGINE_48KHZ_PASS' i2s2_48khz.log
echo "PASS"
