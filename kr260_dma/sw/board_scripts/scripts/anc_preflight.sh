#!/bin/bash
# Automates the automatable portion of LAB_GUIDE.md's bring-up checklist
# (status/selftest/clock-check + an ambient-level sanity check). Run this
# before identify/live on a first-time setup, after any physical change
# (mic/speaker moved, board reloaded), or any time something seems off.
#
# This does NOT replace the physical channel-mapping tap test (LAB_GUIDE.md
# section 2) -- that needs a human tapping each mic while watching levels;
# use scripts/anc_monitor.sh for that.
set -e
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
eval "$("$DIR/scripts/find_uio.sh")"
TOOL="sudo $DIR/kr260_anc_tool"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "### status"
$TOOL status -r "$REG_UIO" -u "$DMA_UIO" | tee "$TMP/status.out"
echo
echo "### selftest"
$TOOL selftest -r "$REG_UIO" -u "$DMA_UIO" | tee "$TMP/selftest.out"
echo
echo "### clock-check"
$TOOL clock-check -r "$REG_UIO" -u "$DMA_UIO"
echo
echo "### ambient level check (5s, no audio enabled beyond monitor itself)"
$TOOL monitor -t 5 -r "$REG_UIO" -u "$DMA_UIO" | tee "$TMP/monitor.out"

echo
echo "=============================="
echo "PREFLIGHT SUMMARY"
echo "=============================="
grep -q "version=0x46584c31 (ok)" "$TMP/status.out" && echo "PASS  version" || echo "FAIL  version (wrong/stale bitstream?)"
grep -q "audio_clk_locked=1" "$TMP/status.out" && echo "PASS  clk_locked" || echo "FAIL  clk_locked (clocking problem)"
grep -q SELFTEST_PASS "$TMP/selftest.out" && echo "PASS  selftest" || echo "FAIL  selftest"

last_adc=$(grep -o 'adc_peak_q23=[0-9]*' "$TMP/monitor.out" | tail -1 | cut -d= -f2)
last_dac=$(grep -o 'dac_peak_q23=[0-9]*' "$TMP/monitor.out" | tail -1 | cut -d= -f2)
if [ -n "$last_adc" ] && [ "$last_adc" -gt 0 ] 2>/dev/null; then
  echo "PASS  ambient mic level nonzero (adc_peak_q23=$last_adc -- reference mic + preamp live)"
else
  echo "WARN  ambient mic level is zero (adc_peak_q23=${last_adc:-?}) -- check mic/preamp wiring"
fi
if [ "$last_dac" = "0" ]; then
  echo "PASS  dac silent at rest (dac_peak_q23=0)"
else
  echo "WARN  dac_peak_q23=${last_dac:-?}, expected 0 at rest"
fi

echo
echo "Still needed before identify/live (manual, needs a human at the board):"
echo "  - Confirm the Pmod I2S2 is seated correctly."
echo "  - Channel-mapping tap test: tap/speak into one mic at a time while"
echo "    running 'scripts/anc_monitor.sh 5' and confirm adc_peak_q23"
echo "    responds only for the REFERENCE mic (left/tip). See LAB_GUIDE.md"
echo "    section 2 -- if reversed, swap the physical wiring, not software."
