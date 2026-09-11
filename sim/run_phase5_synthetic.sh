#!/usr/bin/env bash
# Reproducible simulation gate. Physical codec, DDR DMA, and timing closure
# remain separate hardware gates; see the generated summary.json.
set -eo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
source "${XCELIUM_ENV:-$HOME/xc2403.env}" -64bit
set -u
suite=${1:-smoke}
mode=${2:-all}
case "$suite" in smoke) ns=1024;; full) ns=48000;; *) echo 'usage: run_phase5_synthetic.sh [smoke|full] [all|serial] [white|tone|known]' >&2; exit 2;; esac
case "$mode" in all|serial) ;; *) exit 2;; esac
out="$root/sim/phase5_results/$suite"
mkdir -p "$out/vectors"
# Do not leave an old pass marker after an interrupted/failed rerun.
printf '{"status":"RUNNING"}\n' > "$out/run_status.json"
trap 'code=$?; if (( code )); then printf "{\"status\":\"FAIL\",\"exit_code\":%d}\n" "$code" > "$out/run_status.json"; fi' EXIT
if [[ "$mode" == all ]]; then
  PHASE5_COMPAT_SAMPLES="$ns" "$root/sim/run_phase5_units.sh" > "$out/units.log" 2>&1
  cd "$root/matlab"
  matlab -batch "gen_phase5_synthetic_vectors('$out/vectors',$ns,750,1050)" > "$out/generator.log" 2>&1
  cd "$out"
  sha256sum vectors/* > vectors.sha256
  git -C "$root" rev-parse HEAD > revision.txt
  git -C "$root" diff > source.diff
  (cd "$root"; sha256sum rtl/*.sv tb/phase5/* matlab/*phase5*.m sim/run_phase5*.sh sw/phase5_live_test.c) > source.sha256
  for case_id in 0 1 2 3 4 5; do
    xrun -64bit -sv -access +r -top tb_phase5_id +incdir+"$out/vectors" \
      "$root/tb/phase5/tb_phase5_id.sv" "$root/rtl/anc_fxlms_24k_bram.sv" \
      "$root/rtl/nlms_gain_div_q23.sv" "$root/rtl/udiv64_seq.sv" \
      +vectors="$out/vectors" +case="$case_id" -l "id_$case_id.log"
    rg -q '^PHASE5_ID_PASS' "id_$case_id.log"
  done
  scenarios=(white tone known)
else
  scenarios=("${3:-white}")
fi
for scenario in "${scenarios[@]}"; do
  extra=()
  case "$scenario" in white) ;; tone) extra+=(+tone +reidentify);; known) extra+=(+tone +known);; *) exit 2;; esac
  mkdir -p "$out/serial_$scenario"
  cd "$out/serial_$scenario"
  xrun -64bit -sv -access +r -top tb_phase5_serial +incdir+"$out/vectors" \
    "$root/tb/phase5/phase5_math_pkg.sv" "$root/tb/phase5/tb_phase5_serial.sv" \
    "$root/rtl/audio_clk_gen.sv" "$root/rtl/i2s_rx.sv" "$root/rtl/i2s_tx.sv" \
    "$root/rtl/audio_cdc_fifo.sv" "$root/rtl/audio_output_stage.sv" \
    "$root/rtl/fxlms_live_stream.sv" "$root/rtl/fxlms_core_arbiter.sv" \
    "$root/rtl/anc_fxlms_24k_bram.sv" "$root/rtl/nlms_gain_div_q23.sv" \
    "$root/rtl/udiv64_seq.sv" +vectors="$out/vectors" "${extra[@]}" -l serial.log
  rg -q '^PHASE5_SERIAL_PASS' serial.log
done
if [[ "$mode" == all ]]; then
  cd "$root/matlab"
  matlab -batch "analyze_phase5_synthetic('$out')" > "$out/analysis.log" 2>&1
  python3 "$root/tb/phase5/plot_results.py" "$out"
  printf '{"status":"PASS","scope":"synthetic_simulation","suite":"%s"}\n' "$suite" > "$out/run_status.json"
else
  printf '{"status":"PASS","scope":"serial_only","scenario":"%s"}\n' "${scenarios[0]}" > "$out/run_status.json"
fi
