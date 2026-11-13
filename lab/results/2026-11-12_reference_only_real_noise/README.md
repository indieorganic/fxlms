# Reference-only FIR: real-noise board experiment

Completed after the board connection was restored. All 24 captures (three paired
OFF/ON repetitions for four files) passed transport, marker, volume and guard
checks. Nine pairs passed the independent reference alignment test; all three
park-noise pairs failed alignment and are excluded from attenuation claims.

| Noise | Median 180–1000 Hz reduction (range) | Median overall reduction | Matched pairs |
|---|---:|---:|---:|
| Airplane interior | 1.45 dB (0.92–1.65) | 0.63 dB | 3/3 |
| City noise | 1.58 dB (0.81–1.75) | 0.52 dB | 3/3 |
| Factory fan | 0.44 dB (0.42–0.80) | -0.07 dB | 3/3 |
| City park | Inconclusive: weak reference correlation | Not accepted | 0/3 |

Positive dB means reduction. These steady-window metrics cover 5–26 seconds,
with ANC enabled at 3–27 seconds. The frozen controller gives modest in-band
benefit for airplane and city clips and smaller benefit for the factory fan.
There is no consistent overall benefit for the fan. Benefit also varies with
segment: city-noise last-six-second band reduction ranges from −0.85 to 2.84 dB.
This does not establish broad cancellation across arbitrary real noise.

The park reference OFF-window correlations are too weak to reliably pair the
recordings; an unaligned RMS difference is not accepted as ANC performance.
Linear fractional alignment can alter high-frequency energy, so the overall
metric has additional interpolation uncertainty. See `performance.json` for
per-pair values, `*_analysis/alignment.json` for timing checks, and
`real_noise_reduction.png` for medians and ranges.

All 6,912,110 main-test controller commands matched the MATLAB integer
oracle exactly. All decoded ON commands have 532-cycle latency; steady DAC
mapping has zero mismatches. Peak DAC was 6421 Q23 (0.00076544 FS), below the
58982 guard. Both microphones remained unclipped. Error samples were used only
for analysis. Exact digital replay verifies implementation, not acoustic model
accuracy. `replay_results.json` also retains the two earlier preflight replays.

Production `kr260_axil_dma_engine3` is restored and verified (selftest, clock,
513-frame record and expected image hash). Mode=0, output gain=0, mute=1.
Host playback is stopped; host master remains 50%. See `restored.json` and
`production_restored.log`. The experiment is retained with its implementation and reproduction scripts.

## Earlier preflight and interruption

Before the temporary network loss, airplane-interior preflights gave 0.35 dB
band reduction with quarter coefficients and 1.65 dB with full coefficients.
Both matched MATLAB exactly and had no faults. The board was muted and playback
stopped before connectivity failed. Testing resumed after the user restored the
connection, reloaded the verified REF1 image and passed its startup checks.
These preflights are not included in the three-repeat medians above.

This tests the frozen 256-tap reference-only controller from
`../2026-11-12_reference_only_fir/` on real acoustic playback. The error microphone
is recorded for analysis only; there is no error-derived controller adaptation,
output gain selection, or runtime error guard. Coefficient selection is not
retrained on these test recordings.

## Reproduction and provenance

The experiment started November 12; board build and playback ran November 13,
2026 (Asia/Taipei). Fresh acoustic-path measurements are in
`../2026-11-12_reference_only_real_noise_calibration/`. Repeated error-path fits
are consistent (24-sample peak delay); the reference-feedback fit remains weak.
`fresh_model_check.json` is a compatibility preflight on earlier validation
input, not a real-noise acoustic result.

The separate REF1 board image (`0x52454631`) and candidate top/tool are local to
this directory. Production board sources and retained image bundles are intact.
`prepare_build.py` and `build_trace3.tcl` build the isolated project;
`bundle_manifest.json` binds deployed artifacts. The bitstream SHA-256 is
`bab94b84e602332ab6a540c8b9742201a4721e041a48910fce3a38d5a54fff90`.
Timing: setup 0.894 ns, hold 0.010 ns, no failing endpoints.

`deploy_board.py` builds the C tool on aarch64, loads the separate app and checks
version, hashes, selftest, clock and DDR. `validate_board.py` runs bit-exact
48,000-frame Phase4 and silent short/30-second REF1 captures. Silent DAC is zero;
all 576,009 long-capture transactions have exactly 532-cycle latency and map to
the preceding raw microphone frame. Board RTL tests and full standalone replay
pass; manifest and decoder tests pass.

`prepare_coefficients.py` exports frozen full and quarter-strength coefficients.
The full coefficient SHA-256 is
`7cf1717859503cf1ee8cbbcdc75c829fff0ff9ed6347d9d9ac98b865ce5f6b46`.
Typed manifests bind format, rate, coefficient count/hash, scaling, ramp,
reference gain, output enable and guards. REF1 bypasses the legacy second output
multiplication: gain word 8388607 enables exact DAC-domain commands, zero mutes.

Run `capture_waves.py preflight` before `capture_waves.py`. Use system Python with
SDK OpenSSL/LD_LIBRARY_PATH overrides removed. Playback uses mono real-noise WAVs
from `wave/`, normalized to 0.02 FS peak at 48 kHz and tiled to 40 seconds where
needed. These are recorded real-noise clips, not fresh non-repeating noise.
Host sink master stays at 50%, checked every 0.5 s during acquisition.
Reference gain is 1; error gain is 0.5; raw recordings retain original ADC values.

Each run records 3 seconds before, 24 seconds with the controller enabled, and
3 seconds after. OFF uses identical coefficients/core activity with the DAC
muted. ON uses the frozen full controller. Main schedule rotates wave order over
three repetitions and reverses OFF/ON order in repetition 2. The core ramp is
64/65536 per sample, limiter 65536 Q23, pre-limiter guard 58982 Q23. An independent
external wrapper watches DAC peaks and duration. Failed records remain diagnostic.

`analyze_pending.py` decodes completed pairs and aligns OFF/ON using only their
reference-mic pre/post ANC-OFF windows. Correlation must exceed 0.7 at both ends
and inferred drift must be below 100 ppm. Rejected alignment is not accepted
as matched attenuation. Main metrics use 5–26 s; last-six-second results are
also retained. Positive dB denotes error-mic reduction. `analyze_replay.m` compares
every captured core command with the independent MATLAB integer MEX oracle.

## Retained evidence

Raw microphone/DAC WAVs, synchronized traces, markers, manifests, measured paths,
board bundle/XSA, verification logs and analysis summaries are retained. Large
derived transaction text and aligned `inputs.mat` files are omitted: regenerate
them with `/usr/bin/python3 analyze_pending.py` before running `analyze_replay`
in MATLAB. Simulator caches and command histories are not evidence.
