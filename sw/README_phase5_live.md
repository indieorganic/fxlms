# Phase-V live I2S ANC control/monitoring tool

`phase5_live_test` is different in kind from `phase3_replay_test`/
`phase4_closed_loop_test`: there is no input-vector file to replay and no
bit-exact reference to compare the result against, because the acoustic
secondary path (codec, amplifier, loudspeaker, room, microphone) is not
deterministic. This is a control/monitoring tool exercising the
register-level bring-up sequence from
`docs/zu15mini_fl1010_pmod_i2s2_connection_plan.md` section 12, not a
vector-replay-and-compare tool — each subcommand corresponds directly to
one step of that procedure.

This requires the RTL's Phase 5 additions (`audio_mmcm`, `audio_clk_gen`,
`i2s_rx`/`i2s_tx`, `audio_cdc_fifo`, `fxlms_live_stream`,
`audio_output_stage`, `peak_meter`, the widened `MODE`/new registers in
`axi_control_regs`, and `fpga_top`'s three-way stream router) — rebuild the
bitstream from the current `rtl/` sources before testing on hardware.

## Synthetic verification and identification

The reproducible Xcelium/MATLAB suite and new `identify -o shat_hex.txt`
command are documented in
[Phase 5 synthetic verification](../docs/phase5_synthetic_verification.md).
This includes the ID/readback/watchdog registers and current capture packet
format. Register-driven identification uses a generated probe, requires an
external secondary path, and exports the learned coefficients.

## Standalone DAC gap

The live wrapper now supplies a generated probe in identification mode.
There is still **no standalone tone generator independent of ADC cadence**.
Every DAC sample comes from `fxlms_live_stream`,
which only produces output once `MODE=2` is selected, the ADC is running,
and the core is processing real samples. The connection plan's section
12.3 "DAC test" (a controlled tone with no ADC/core involved) is therefore
not directly available at the register level in this revision. `monitor`
below (ADC_PEAK/DAC_PEAK, DAC muted) is the closest available substitute —
confirming the whole digital chain is alive and passing plausible-looking
signal levels, without committing to unmuted output. A dedicated bypass
tone generator is a reasonable follow-up if isolated DAC-only bring-up
turns out to be necessary in practice.

## Device tree

No new UIO region is needed for the control registers or DMA — Phase 5
reuses the same `phase3_ctrl_regs`/AXI-DMA/reserved-buffer UIO mappings as
Phase 3/4. The I2S pins themselves are physical FMC/Pmod connections (see
the connection plan), not something Linux maps through UIO.

## Building and running

```sh
cd sw
make phase5_live_test
```

### `clock-check`

Confirms the audio clock domain is real before anything else touches it —
connection-plan section 12.2's clock-only test, at the register level
(`AUDIO_ENABLE=1`, poll `AUDIO_STATUS` bit 0).

```sh
sudo ./phase5_live_test clock-check [-c ctrl-uio] [-t timeout-ms]
```

### `monitor`

Loads `shat`, brings the clock up, selects `MODE=2`, but starts and stays
**muted** (`OUTPUT_GAIN=0`, mute bit set) — prints `ADC_PEAK`/`DAC_PEAK`,
frame count, saturation count, capture-drop count, and the fault-status
bits once a second. Use this to confirm the ADC is picking up real signal
and the whole digital chain is running before ever unmuting the DAC —
corresponds to connection-plan sections 12.4/12.6 (ADC test, FxLMS bypass
monitoring) at the register level.

```sh
sudo ./phase5_live_test monitor -k ../matlab/matlab_out_bittrue_fixed_v2_24k/shat_final_q23_hex.txt [-n seconds]
```

### `record`

Same setup as `monitor`, plus `RECORD_ENABLE=1`, draining the optional
recording tap through DMA S2MM (only — Phase 5 has no MM2S consumer, see
the file's own header comment on why `dma_transfer()`'s usual paired
MM2S+S2MM arming isn't used here) into a raw file of native-endian signed
32-bit `{e[n], y[n]}` pairs, one pair per captured sample. `DAC_left`/
`right` are still driven by the live core the whole time — this does not
mute.

```sh
sudo ./phase5_live_test record -k shat_final_q23_hex.txt -o capture.raw -n 30
```

### `live`

The actual Phase 5 exit criterion: full live ANC. Sets the limiter
threshold and starts muted, then sets the *target* gain and clears mute —
`audio_output_stage.sv` ramps the applied gain toward that target in
hardware at the configured `-r` ramp step, so there is no software-side
ramping loop here (see connection-plan section 12.8's staged gain-ramp
requirement). Polls `AUDIO_STATUS` every second and re-mutes immediately
on any FIFO fault bit.

```sh
sudo ./phase5_live_test live -k shat_final_q23_hex.txt -g 8000000 -l 8000000 -r 4 -n 60
```

`-g` is the target `OUTPUT_GAIN` (signed Q1.23, max positive ~8388607).
`-l` is the limiter threshold (unsigned Q1.23). `-r` is the gain-ramp step
per sample (1–255, larger = faster ramp; 0 selects fixed gain — see
`docs/phase5_i2s_codec_plan.md`'s register-map entry for `OUTPUT_CTRL`).
Start with a conservative `-g`/`-l` and a small `-r`, per the connection
plan's safety requirements (section 13): never skip the muted-start,
never disable the limiter, and keep the loudspeaker away from the
microphones during initial gain tests.

## Verification status

The RTL this tool exercises has been verified bit-exact at the RTL
simulation level (Xcelium) at every layer below the acoustic path itself:
`audio_cdc_fifo` (async-FIFO correctness at genuinely mismatched clock
ratios), `audio_clk_gen`/`i2s_rx`/`i2s_tx` (full I2S framing loopback
against `docs/zu15mini_fl1010_pmod_i2s2_connection_plan.md` section 7's
spec), `audio_output_stage` (gain/limiter/mute/ramp), the shared-core
arbiter (Phase 3/4 regressions replayed bit-exact through the now-shared
core), and the full digital chain end-to-end (reusing the Phase 3 MATLAB
reference vectors as a stand-in ADC signal, since `fxlms_live_stream`'s
core usage is structurally identical to Phase 3's). None of that reaches
the actual acoustic path, the MMCM's real clock-generation accuracy, or
physical I2S electrical behavior — this program is the first exercise of
those.
