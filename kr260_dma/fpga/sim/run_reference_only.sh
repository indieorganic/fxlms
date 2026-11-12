#!/usr/bin/env bash
set -eo pipefail
fpga=$(cd "$(dirname "$0")/.." && pwd)
repo=$(cd "$fpga/../.." && pwd)
evidence=${REFERENCE_EVIDENCE:-$repo/lab/results/2026-11-12_reference_only_fir}
source "${XCELIUM_ENV:-$HOME/xc2403.env}" -64bit
set -u
mkdir -p "$evidence/rtl"
/usr/bin/python3 "$fpga/sim/generate_reference_only_tests.py" "$evidence"
read -r taps fraction < <(/usr/bin/python3 -c 'import json,sys;m=json.load(open(sys.argv[1]));assert m["simulation_candidate_accepted"];print(m["taps"],m["coefficient_fraction"])' "$evidence/manifest.json")
cd "$evidence/rtl"
xrun -64bit -sv -top tb_reference_only_fir \
  "$fpga/rtl/reference_only_fir_core.sv" "$fpga/tb/tb_reference_only_fir.sv" \
  +vectors="$evidence/unit_vectors.txt" -l units.log
rg -q '^REFERENCE_ONLY_UNITS_PASS' units.log
xrun -64bit -sv -top tb_reference_only_replay +define+REFERENCE_TAPS="$taps" \
  "$fpga/rtl/reference_only_fir_core.sv" "$fpga/rtl/reference_only_anc_stream.sv" \
  "$fpga/tb/tb_reference_only_replay.sv" \
  +coefs="$evidence/coefficients.hex" +fraction="$fraction" \
  +replay="$evidence/replay.txt" +errors="$evidence/analysis_error.txt" \
  +max_samples="${REPLAY_SAMPLES:-0}" -l replay.log
rg -q '^REFERENCE_ONLY_REPLAY_PASS' replay.log

# Supported parameter boundaries: one tap, and 1050 taps with zero padding.
for n in 1 1050; do
  coeffile="$evidence/max_taps.hex"; vectorfile="$evidence/replay.txt"; q="$fraction"
  if [ "$n" = 1 ]; then
    coeffile="$evidence/one_tap.hex"; vectorfile="$evidence/one_tap_replay.txt"; q=0
  fi
  xrun -64bit -sv -top tb_reference_only_replay +define+REFERENCE_TAPS="$n" \
    "$fpga/rtl/reference_only_fir_core.sv" "$fpga/rtl/reference_only_anc_stream.sv" \
    "$fpga/tb/tb_reference_only_replay.sv" \
    +coefs="$coeffile" +fraction="$q" +replay="$vectorfile" \
    +errors="$evidence/analysis_error.txt" +max_samples=4096 -l "replay_${n}.log"
  rg -q '^REFERENCE_ONLY_REPLAY_PASS' "replay_${n}.log"
done
