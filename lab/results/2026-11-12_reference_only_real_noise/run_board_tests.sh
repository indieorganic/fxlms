#!/bin/bash
set -eo pipefail
source /home/harry/xc2403.env -64bit
repo=/data/fxlms
out=$repo/lab/results/2026-11-12_reference_only_real_noise
mkdir -p "$out/rtl"
cd "$out/rtl"
/usr/bin/python3 "$repo/kr260_dma/fpga/sim/generate_reference_only_tests.py" "$out/rtl" --unit-only
xrun -64bit -sv -top tb_reference_only_fir "$repo/kr260_dma/fpga/rtl/reference_only_fir_core.sv" "$repo/kr260_dma/fpga/tb/tb_reference_only_fir.sv" +vectors="$out/rtl/unit_vectors.txt" -l core_units.log
rg -q '^REFERENCE_ONLY_UNITS_PASS' core_units.log
files=()
for f in "$repo"/kr260_dma/fpga/rtl/*.sv; do
 case "$f" in *kr260_top.sv|*kr260_axil_top.sv|*kr260_fxlms_top.sv|*kr260_axil_dma_top.sv) ;; *) files+=("$f");; esac
done
for name in reference_board_top delay_capture_top; do
 tb="$out/tb_reference_board_top.sv"
 if [ "$name" = delay_capture_top ]; then tb="$repo/lab/results/2026-11-11_secondary_delay_validation/tb_delay_capture_top.sv"; fi
 xrun -64bit -sv -top "tb_$name" "$tb" "$repo/kr260_dma/fpga/tb/shared_anc_stubs.sv" "$out/kr260_axil_dma_top.sv" "${files[@]}" -l "$name.log"
 rg -q '^(REFERENCE_BOARD_TOP_PASS|DELAY_CAPTURE_TOP_PASS)' "$name.log"
done
evidence=$repo/lab/results/2026-11-12_reference_only_fir
xrun -64bit -sv -top tb_reference_only_replay +define+REFERENCE_TAPS=256 \
 "$repo/kr260_dma/fpga/rtl/reference_only_fir_core.sv" "$repo/kr260_dma/fpga/rtl/reference_only_anc_stream.sv" \
 "$repo/kr260_dma/fpga/tb/tb_reference_only_replay.sv" +coefs="$evidence/coefficients.hex" \
 +fraction=29 +replay="$evidence/replay.txt" +errors="$evidence/analysis_error.txt" -l core_replay.log
rg -q '^REFERENCE_ONLY_REPLAY_PASS' core_replay.log
