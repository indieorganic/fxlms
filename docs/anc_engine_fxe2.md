# anc-engine FXE2 implementation

FXE2 (`0x46584532`, mode 6) implements the numerical and protection changes
recommended in [the port review](anc_engine_port_review.md). FXE1 remains a
separate app and binary for comparison. Both other cores retain their modes.

## Arithmetic and configuration

`anc_engine_core.sv` now defaults to signed 32-bit **Q24 weights**, Q15 internal
audio and secondary-path taps, and a 64-bit FIR accumulator. The long-filter
gradient shift changes from 34 to 24: weight precision increases by ten bits
without changing nominal adaptation gain. The physical weight bound remains
±4. The filter still has 1024 controller taps and 750 SHAT taps at 24 kHz.
The worst tested sample latency remains 2059 PL clocks, below 4096.

`WEIGHT_Q=14, LEGACY_PROTECTION=1` reproduces the old implementation for
regression. This is a synthesis parameter combination, not a runtime mode.
FXE2 disables the old cross-microphone supervisor and internal-output watchdog;
physical protection is supplied separately as described below.

`--engine-mu 0..32767` sets the Q15 multiplier independently of weight precision
(default 24576; zero freezes updates). It uses reserved coefficient address
1000, with low 16 data bits. Writes are accepted only when the core is idle.
The top filters reserved writes out of the other two cores. A DMA reset
restores default mu; an ANC start clears weights/history/diagnostics while
preserving mu and SHAT.

Additional split low24/high8 debug words, starting at SHAT read address 774:

| Addresses | Meaning |
|---|---|
| 774–775 | Number of nonzero coefficient updates |
| 776–777 | Maximum absolute update, in weight integer units |
| 778–779 | Peak weight infinity norm over the run, in weight integer units |
| 780–781 | Weight fractional bits (24) |
| 782–783 | Mu Q15 |

Existing 750–773 diagnostics remain available. Counters must be read after
stopping the core; split live reads are not atomic.

## Effective secondary path

FXE2 engine commands require identification gains explicitly:

```
S_effective = S_identified * (live_DAC_gain / ID_DAC_gain)
                         * (live_error_gain / ID_error_gain)
```

Output gain is signed, so this also handles polarity. Reference input gain
is not a secondary-path scaling factor. The tool rejects missing/invalid
provenance, Q23 overflow, or an entirely zero Q15 effective path for nonzero
output gain. Zero output gain deliberately loads a zero effective path.
After upload, it verifies every shared SHAT word and the engine mu readback.
This verifies transfer/configuration, not the accuracy of the acoustic path.

Recording metadata includes the source filename, gains, applied scale, mu,
and FNV-1a checksums of source/effective Q23 words (three little-endian bytes
per tap). Checksums identify coefficient contents; they are not cryptographic.
Input files remain unchanged. Different physical placement or speaker volume
requires re-identification. Engine commands still default to zero output gain.

Example, using an identification performed at DAC gain +0.03125 and error
input gain 0.5:

```bash
sudo ./kr260_anc_tool engine-record -r /dev/uio5 -u /dev/uio4 \
  -s fresh_id_shat.hex -o engine_200hz -t 8 \
  --ref-gain 0.5 --err-gain 0.5 \
  --engine-id-gain 0.03125 --engine-id-err-gain 0.5 \
  --engine-mu 24576 -g 131072 -l 65536
```

Here live gain is +0.015625 and effective SHAT scale is 0.5. Rediscover UIO
numbers after reloading an app. The example's levels are lab trial settings,
not validated limits for arbitrary speakers or microphone arrangements.

## Independent physical protection

`anc_engine_guard` (in the same RTL file) runs in the audio clock domain on
**raw** reference/error ADC samples and the actual gain/limiter-stage DAC
output. It gathers a muted baseline before mode 6, freezes that baseline on
entry, and latches a force-mute condition until DMA reset. It does not depend
on the ANC's input gains or reset the learned weights on a trip.

`engine-record` already has a three-second baseline. `engine-live` now enables
audio while muted in idle mode for 1.5 seconds before entering mode 6.

| Trip bit | Condition |
|---|---|
| 0 | Raw error peak reaches 0.9 full scale, regardless of DAC activity |
| 1 | Error power exceeds 4× baseline **and** baseline-normalized error/reference ratio exceeds 4×, sustained for 20 ms |
| 2 | Half-difference error power exceeds 8× its baseline, 1024 Q15-squared units, and one-quarter error power, sustained for 4 ms |
| 3 | Entered engine mode without at least one second of baseline |

Growth tests require actual nonzero DAC activity and 100 ms initial settling.
Powers use a 1/64 EMA; the hold periods follow detection, not the first
physical change. The half-difference check targets high-frequency growth;
it is not a full spectrum analyzer. Baseline power floors are 64 Q15-squared
units. A loud external event can legitimately trigger the raw peak latch.
The tests demonstrate selected cases, not exhaustive acoustic stability.

Guard debug words at 800–815 are reason, raw error peak, nonzero DAC frames,
physical DAC peak, baseline frames, reference/error/high-frequency baseline
powers, each split low24/high8. Read after stopping; telemetry remains until
DMA reset. A trip returns exit code 3 while retaining valid DDR capture files
and marks the run invalid for attenuation comparison. Existing transport
faults and marker validation still apply independently.

## Reproduction and verification

```bash
python3 kr260_dma/fpga/sim/anc_engine/run_reference.py --q24
python3 kr260_dma/fpga/sim/anc_engine/run_recorded.py
(cd kr260_dma/fpga/sim && ./run_units.sh)
gcc -O2 -Wall -Wextra -o /tmp/test_engine_config \
  kr260_dma/sw/tests/test_engine_config.c -lm -lpthread
/tmp/test_engine_config
vivado -mode batch -source kr260_dma/fpga/build_axil_dma_record.tcl
```

The permanent recorded fixture is the first 24,000 ANC-on frames from the
200 Hz engine run in `lab/results/2026-10-14_three_core_tone_sweep_75pct/`,
converted from raw Q23 PCM using input gain 0.5 then truncated to Q15. Its
SHAT is that run's measured identification, truncated to Q15. It intentionally
retains the old unscaled SHAT to reproduce the numerical dead zone; it is not
an effective-path acoustic benchmark. Q14 gives zero output on all frames;
Q24 gives 23,744 nonzero outputs. Both match configured C output, telemetry
and final weights exactly.

The Q24 synthetic regression covers 42,600 samples, saturation and restart.
Dedicated tests cover mu freeze, clamps, retained configuration, diagnostic
reset, unequal microphone levels, common noise bursts, wrong-path-like error
growth, high-frequency growth, independent raw peak, missing baseline and
latched diagnostics. The full board-port suite also tests legacy Q14, audio
transport, other cores, mode drain and SHAT persistence.

Build/deployment and physical test evidence are in
`lab/results/2026-10-14_anc_engine2/`. The first candidate's Phase4 check found
an incorrectly filtered register-block output connection; that build was
rejected and the connection corrected before acoustic testing. Its evidence
is retained under `initial_load_filter_failure/`.

## Verified build and board results (2026-10-14)

Final bitstream SHA-256:
`7fa9cb52bebb7cd50a44423271d001799deb0cd2ffc4fd75ca52fb3d15f52711`.
Bundle: `kr260_dma/fpga/app_axil_dma_engine2/`. XSA:
`kr260_dma/fpga/kr260_axil_dma_engine2_top.xsa`.
Vivado 2024.2 reported setup slack 1.687 ns and hold slack 0.011 ns;
utilization was 17,370 LUTs, 16 BRAM tiles and 53 DSPs.

Deployed separately on 192.168.2.226 as `kr260_axil_dma_engine2`, with tool
`/home/ubuntu/kr260_axil_dma/engine2_test/kr260_anc_tool`.
On-device aarch64 compilation, selftest, clock check, 513-frame recording,
48,000-sample bit-exact Phase4, silent captures of all three cores, engine-live,
and a 720,000-frame/30-second engine capture passed. A nondefault mu of 12345
also passed hardware readback. No live faults or recording overflow occurred.

Fresh identification used the previous +0.03125 output gain. Two bounded
12-second engine trials used +0.015625 live gain, 0.5/0.5 input gains, mu 24576,
a 65536-Q23 DAC limiter. The final audit found host master volume was raw
62/65536 (displayed 0%), rather than the expected 75%. These initial trials
are invalid for acoustic comparison:

| Requested host tone | Nonzero weight updates | Physical DAC peak, Q23 | Guard / ADC clipping |
|---|---:|---:|---|
| 200 Hz | 275,463,686 | 160 | none |
| 500 Hz | 275,145,229 | 140 | none |

Both runs had zero internal saturation, weight clamps, transport faults or
record overflow. Replaying each run's 288,006 recorded input pairs through
independently configured C reproduced all eleven original telemetry words,
sample count, nonzero-update count, maximum update and peak weight norm
exactly. C output peaks of 40/35 Q15 map to the observed 160/140 Q23 DAC peaks.
Hardware per-frame controller outputs were not recorded, so this comparison
is of final diagnostics and peaks, not a per-frame hardware-output comparison.

**The initial near-muted-host trials did not demonstrate cancellation.** The requested tones were weak
relative to background: the before-ANC error-band RMS was only about 4.9% and
4.0% of total error RMS. The dominant error component was around 260–261 Hz.
Measured 200/500 Hz band changes were −3.12/−1.39 dB reduction, while total
RMS changes were −0.45/+0.08 dB. These measurements cannot distinguish controller effects from background
variation and are not reliable algorithm performance points. The functional checks establish
that the Q14 dead zone is removed and the FPGA agrees with the model; they
do not establish useful physical cancellation in this setup. The host volume was subsequently corrected to 75% for a separate bounded
repeat under `lab/results/2026-10-14_anc_engine2_75pct/`.
No broadband trial was run. The board and host were left silent.


### Corrected-volume physical acceptance

The host mixer was restored to the previously requested **75%** (raw 49152),
verified during each playback, and the bounded 200/500 Hz trials were repeated
with fresh identification. FPGA gains, mu, limiter and physical speaker controls
were unchanged. These are separate results in
`lab/results/2026-10-14_anc_engine2_75pct/`.

| Host tone | Error-tone reduction | Total error RMS reduction | ANC-off tone recovery vs initial baseline | DAC peak Q23 |
|---|---:|---:|---:|---:|
| 200 Hz | **32.32 dB** | **11.29 dB** | −0.012 dB | 14388 |
| 500 Hz | **25.29 dB** | **1.98 dB** | −0.034 dB | 5336 |

Each trial contains 3 seconds off, 12 seconds ANC, and 3 seconds off. Metrics
compare two-second windows before ANC and at its tail; tone power integrates
±5 Hz with a one-second Welch segment. The two-second post-ANC windows recover
the original tone levels within 0.04 dB. Both microphones clearly contain the
requested stimulus in preflight captures. No raw clipping, internal saturation,
weight clamps, guard trips, live faults, capture drops or recording overflow
occurred. The recorded-input C replay again matches all final core telemetry,
sample/update counts, maximum update and peak weight norm exactly.

This establishes useful cancellation for these **two single-tone cases** with
the present setup. It does not establish broadband performance, performance at
all sweep frequencies, or robustness to moved microphones/speakers. Keep the
independent physical guard and conservative output limits for further trials.
The host was stopped and the board left with audio disabled, gain zero and
mute asserted; host master remains at 75%.
