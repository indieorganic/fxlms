#!/bin/bash
# Full regression: selftest, phase4 (bit-exact digital regression), play,
# record, wav-loopback, and a brief live ANC loopback -- the same sequence
# used to verify kr260_axil_dma on real hardware
# (see docs/kr260_axil_live_anc_port.md section 11).
#
# Each step is best-effort (a failure doesn't stop the rest) so you get a
# full picture in one run; see the summary at the end.
#
# Usage: scripts/run_regression.sh [--skip-record]
#   --skip-record  skip the record/wav-loopback steps (useful if you know
#                   this board's S2MM DMA channel is currently wedged --
#                   see RUNBOOK.md section 7 -- a power cycle clears it)

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$DIR"

SKIP_RECORD=0
[ "$1" = "--skip-record" ] && SKIP_RECORD=1

eval "$(scripts/find_uio.sh)" || exit 1
TOOL="sudo ./kr260_anc_tool"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

declare -a RESULTS
pass() { RESULTS+=("PASS  $1"); }
fail() { RESULTS+=("FAIL  $1"); }

echo "### selftest"
if $TOOL status -r "$REG_UIO" -u "$DMA_UIO" && \
   $TOOL selftest -r "$REG_UIO" -u "$DMA_UIO" | tee "$TMP/selftest.out"; then
  grep -q SELFTEST_PASS "$TMP/selftest.out" && pass "selftest" || fail "selftest (no SELFTEST_PASS)"
else
  fail "selftest (command error)"
fi
echo

echo "### phase4 (digital closed-loop regression)"
if $TOOL phase4 -r "$REG_UIO" -u "$DMA_UIO" \
    -k phase4_data/shat_final_q23_hex.txt \
    -p phase4_data/s_true_q23_int.txt \
    -x phase4_data/x_q23_int.txt \
    -d phase4_data/d_q23_int.txt \
    -y phase4_data/y_q23_int.txt \
    -e phase4_data/e_q23_int.txt | tee "$TMP/phase4.out"; then
  grep -q "PHASE4_CLOSED_LOOP: PASS" "$TMP/phase4.out" && pass "phase4" || fail "phase4 (mismatches found)"
else
  fail "phase4 (command error)"
fi
echo

echo "### live ANC loopback (3s, ADC->DAC passthrough)"
if $TOOL loopback -t 3 -r "$REG_UIO" -u "$DMA_UIO" | tee "$TMP/loopback.out"; then
  adc=$(grep -o 'adc_peak_q23=[0-9]*' "$TMP/loopback.out" | tail -1 | cut -d= -f2)
  dac=$(grep -o 'dac_peak_q23=[0-9]*' "$TMP/loopback.out" | tail -1 | cut -d= -f2)
  faults=$(grep -o 'live_faults=0x[0-9a-f]*' "$TMP/loopback.out" | tail -1 | cut -d= -f2)
  if [ "$adc" = "$dac" ] && [ "$faults" = "0x0" ]; then
    pass "live loopback (adc==dac=$adc, faults=$faults)"
  else
    fail "live loopback (adc=$adc dac=$dac faults=$faults)"
  fi
else
  fail "live loopback (command error)"
fi
echo

echo "### play"
if [ -f tone_1khz.wav ]; then
  if $TOOL play -i tone_1khz.wav -r "$REG_UIO" -u "$DMA_UIO"; then
    pass "play"
  else
    fail "play (command error)"
  fi
else
  fail "play (tone_1khz.wav missing)"
fi
echo

if [ "$SKIP_RECORD" = "1" ]; then
  echo "### record / wav-loopback: skipped (--skip-record)"
else
  echo "### record"
  rm -f "$TMP/rec_left" "$TMP/rec_right"
  if $TOOL record -o "$TMP/rec" -n 48000 -B 24 -r "$REG_UIO" -u "$DMA_UIO"; then
    if [ -f "$TMP/rec_left" ] && [ -f "$TMP/rec_right" ]; then
      pass "record"
    else
      fail "record (output files missing)"
    fi
  else
    fail "record (command error -- if S2MM_SR is stuck at 0x0, this board's DMA may need a power cycle, see RUNBOOK.md section 7)"
  fi
  echo

  echo "### wav-loopback"
  if [ -f tone_1khz.wav ]; then
    rm -f "$TMP/wl_left" "$TMP/wl_right"
    if $TOOL wav-loopback -i tone_1khz.wav -o "$TMP/wl" -r "$REG_UIO" -u "$DMA_UIO"; then
      pass "wav-loopback"
    else
      fail "wav-loopback (command error)"
    fi
  else
    fail "wav-loopback (tone_1khz.wav missing)"
  fi
  echo
fi

echo "=============================="
echo "REGRESSION SUMMARY"
echo "=============================="
for r in "${RESULTS[@]}"; do echo "$r"; done
echo
if printf '%s\n' "${RESULTS[@]}" | grep -q '^FAIL'; then
  echo "Overall: FAIL"
  exit 1
else
  echo "Overall: PASS"
  exit 0
fi
