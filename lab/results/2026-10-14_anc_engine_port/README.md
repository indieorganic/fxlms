# KR260 anc-engine third core

Source revision: `dccd0f13ee2a3b462628ede64b141d3099c7cda2` from
<https://github.com/shahirAhmed06/anc-engine>. Apache-2.0 source/license/notice
are retained under `third_party/anc-engine/`.

The combined design adds `CW_MODE=6` and identifies as `FXE1` (`0x46584531`).
The first two cores remain FxLMS in mode 2 and Aurras in mode 5. All share
the I2S interface, microphone gains, output stage and REC2 DDR recording.
Operator instructions: `lab/guides/ANC_ENGINE_COMPARISON.md`.

## Port and verification

- Sequential RTL implementation with Q15 audio/path and Q14 weights, preserving
  upstream differenced updates, normalization, saturation, watchdog and supervisor.
- Extended from 32/16 taps at 16 kHz to 1024/750 taps at 24 kHz. Filtered-x
  accumulation is widened to 64 bits; Q1.23 interface samples/taps are truncated
  to Q15 and controller output is shifted back to Q1.23.
- The gradient shift is 34 rather than upstream 29, reducing the step by 32.
  `step_sweep.json` records why: the original step tripped the watchdog in the
  long-filter synthetic 400 Hz plant, whereas shift 34 achieved 19.45 dB tail
  reduction with no output saturation or watchdog trip. This short, idealized
  tuning test does not establish physical-room performance.
- Configured upstream C vs RTL: 32,600 samples for the small configuration and
  42,600 for KR260. Every output and all 12 telemetry fields matched; all final
  filter weights matched. Full-scale saturation, long path tails, watchdog
  mute/recovery and supervisor resets are exercised explicitly.
- Maximum normal sample time: 2059 PL clocks, approximately 20.6 us at 100 MHz.
- Xcelium live-wrapper test: 600 frames against C through ADC/DAC CDC, with
  restart and shutdown during an active calculation. Full board-port unit suite
  passed, including the existing FxLMS path-persistence and mode-drain regressions.
- The new C tool compiled on x86 and the aarch64 board; the old FXA1 image
  correctly rejected the engine commands before any mode-6 activation.

See `rtl_validation.json`, `anc_engine_full_reference.log`,
`anc_engine_reference.log`, `anc_engine_live.log`, `engine_unit_suite.log`,
`old_image_rejection.log` and `synthetic_diagnostics.json`.

The C oracle is configured from unmodified vendored sources by
`kr260_dma/fpga/sim/anc_engine/run_reference.py`. Its widened accumulator is
intentional: signed 32-bit overflow in the upstream FIR is not a portable
reference behavior. This port does not claim equivalence to overflow-dependent
execution of the original C.

## Hardware and acoustic evidence

The FXE1 image is deployed separately as `kr260_axil_dma_engine` on
192.168.2.226; tool `~/kr260_axil_dma/engine_test/kr260_anc_tool`, register
UIO `/dev/uio5`, DMA `/dev/uio4` at deployment. Existing apps remain installed;
boot defaults were not modified. The bitstream SHA-256 is
`af9a6ed91cac9429ca2b5aa36d0c84110490c7b0cc7c995dc833b7368a782b80`.
Vivado 2024.2 final timing passed: setup WNS **1.417 ns**, hold WHS **0.010 ns**.
Placed utilization: 16,450 LUTs, 16 BRAM tiles and 34 DSPs for the combined design.
Some memories map to distributed RAM; the synthesized implementation is not
entirely BRAM-backed. See `build_manifest.json` and timing/utilization reports.

Hardware checks passed: selftest, clocks, 513-frame DDR recording, bit-exact
Phase4 (48,000 y/e samples, 14.17 dB synthetic reduction), all three cores'
short silent captures, direct engine-live and a 30-second engine recording.
The latter captured 720,000 stereo frames and processed 576,009 engine frames
in its 24-second ANC interval; zero FPGA faults/record overflow, engine
saturation, clamps, watchdog trips or supervisor resets. Output gain was zero
for these transport checks. See `deployment.json` and `silent_validation.json`.

The acoustic script writes `acoustic_ab.json`; the analyzer writes
`comparison.json` and `comparison.png`. Those measurements are distinct from
the silent transport and synthetic algorithm checks above.

## Initial physical comparison: engine configuration failed

Fresh path ID completed 480007 samples with zero FPGA faults/overflow. Each
trial then recorded 3 seconds off, 14 seconds ANC and 3 seconds off using the
same host noise file. The analysis removes DC and compares the settled pre-ANC
window against the last 3.5 seconds of ANC. Positive reduction means quieter.

| Core | Error AC RMS reduction | 180–1000 Hz reduction | Raw error clipping |
|---|---:|---:|---:|
| Aurras delay-only, +0.5 output | −1.61 dB | −0.17 dB | 0 |
| Existing FxLMS, −0.25 output | +1.12 dB | +3.38 dB | 0 |
| anc-engine, +0.25 output | **−31.10 dB, failed** | −6.35 dB | **24846 samples** |

The engine trial's error spectrum is dominated near **11.2 kHz**, outside the
target noise band. Reference RMS changed only +0.026 dB; error RMS returned
near baseline after disabling ANC. This is a physical instability despite
valid FPGA transport. Because the ADC clipped, its measured RMS increase is
not a valid attenuation benchmark and can understate the actual failure.

The engine reported zero output/internal saturation, weight clamps, watchdog
trips and supervisor resets. These counters do not detect raw ADC clipping.
At the end, `2*y_pow = 6694802` was below `e_pow = 65585815`, so the upstream
watchdog's own-output gate was false. Its power-ratio assumptions are not
validated for our speaker/microphone gain. The supervisor requires an entire
second of continuously armed excess error; its zero trip count alone does not
establish why that condition was not reached. The physical root cause of the
high-frequency instability is not established. Check bandwidth and effective
path phase/gain before changing the adaptation rule or claiming an RTL defect.

All playback and ANC stopped at the end. Final engine commands default to
zero output gain, and the host comparison script defaults its engine trial to
zero too. `ANC_ENGINE_GAIN_Q23` can explicitly select a test gain, but the
captured +0.25 configuration above is known to fail. This preserves the port
as a reproducible comparison core without treating the failed setting as a
working acoustic configuration.

The final tool was recompiled on aarch64 and both no-`-g` engine commands
were exercised. Register readback confirmed audio-enable=0, output-gain=0,
output-mute=1 after completion (`final_tool_validation.json`). The generic
`plot_cable_tone_anc.py` marker reader also accepts the engine's algorithm
name and telemetry fields.

![Three-core error RMS and full-band error spectra](comparison.png)

```bash
/usr/bin/python3 lab/results/2026-10-14_anc_engine_port/check_old_image.py
/usr/bin/python3 lab/results/2026-10-14_anc_engine_port/deploy_board.py
/usr/bin/python3 lab/results/2026-10-14_anc_engine_port/validate_board.py
/usr/bin/python3 lab/results/2026-10-14_anc_engine_port/verify_silent_default.py
/usr/bin/python3 lab/results/2026-10-14_anc_engine_port/run_acoustic_ab.py
/usr/bin/python3 lab/results/2026-10-14_anc_engine_port/analyze_comparison.py
```

`check_old_image.py` applies only before deploying FXE1. The scripts use board
192.168.2.226, install a separate app, compile on-device and discover UIO devices.
They remove inherited PetaLinux OpenSSL environment overrides for host Paramiko.
`validate_board.py` uses zero output gain: it tests transport, not attenuation.
The acoustic script identifies at +0.25 output gain, then uses the existing
repeatable host noise file. Mic gains remain 0.5/0.5. It uses +0.5 for the Aurras
delay-only baseline, −0.25 for legacy FxLMS and used +0.25 for the captured anc-engine trial, reflecting
their different output conventions. These are exploratory sequential trials;
they do not establish an algorithm ranking independent of gain, placement or
path-model accuracy. Host output volume and physical speaker volume are not adjusted.
