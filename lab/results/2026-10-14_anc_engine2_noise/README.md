# anc-engine FXE2 noise-pattern test — 2026-10-14

Board **192.168.2.226**, `kr260_axil_dma_engine2` (FXE2), tool
`/home/ubuntu/kr260_axil_dma/engine2_test/kr260_anc_tool`.

## Setup

Used the same saved `noise2` pattern as earlier tests: 300, 440 and 600 Hz
tones plus Gaussian noise limited to 180–1000 Hz, 6% PCM peak. Host master
was explicitly set to **75%** and verified during playback (raw 49152).
Physical speaker controls were unchanged. The exact stimulus and SHA-256 are
saved in `host_noise2.wav` and `summary.json`.

With host playback off, fresh 20-second identification at FPGA output gain
+0.03125 and reference/error input gains 0.5 passed without clipping.
ANC then used output gain **+0.015625**, input gains 0.5/0.5, mu 24576 and
an effective SHAT scale of 0.5. Limiter: 65536 Q23; external DAC guard: 58982
Q23. The independent FPGA raw-error peak/growth/high-frequency guard remained
enabled.

One continuous host stream spanned preflight and the complete 30-second
recording: **3 s ANC off, 24 s ANC on, 3 s off**. All 720000 raw stereo
frames were captured; ANC markers are frames 72003–648011 inclusive.

## Results

Positive values mean error reduction. The late window is the final two
seconds of ANC, compared with a two-second pre-ANC baseline. Spectral metrics
use one-second Welch segments and ±5 Hz bands around each tone.

| Error-microphone metric | Late reduction |
|---|---:|
| Overall AC RMS | **2.59 dB** |
| Complete injected 180–1000 Hz band | **3.63 dB** |
| 300 Hz | **10.23 dB** |
| 440 Hz | **6.20 dB** |
| 600 Hz | **−0.14 dB** (slight increase) |
| Injected band excluding the three tone bands | **0.23 dB** |
| 4–12 kHz | 0.04 dB |

Overall RMS reduction was 0.42 dB early, 2.65 dB mid-run and 2.59 dB late.
Reference RMS increased 0.14 dB late; the final ANC-off error RMS was 0.37 dB
above its initial baseline. The error rose again after ANC stopped.

**This run reduced mainly the 300/440 Hz components.** It does not demonstrate
substantial cancellation of the noise between tones: the 0.23 dB non-tone
change is small relative to the 1.19 dB initial/final off-baseline difference
in that band. The 600 Hz component was essentially unchanged. This is one
mixed-noise trial, not a general broadband acceptance result or a controlled
comparison against the other two cores.

## Validity and final state

- Zero raw ADC clipping, internal saturation, weight clamps or guard trips.
- Zero live faults, recording overflow and capture drops; clock locked.
- 576009 ANC samples and 552932506 nonzero coefficient updates.
- Physical DAC peak 6504 Q23 (approximately 0.000775 FS), below both limits.
- Board audio disabled, output gain zero, output muted; host playback stopped.
- Host master remains at 75%.

## Files and repeat procedure

`summary.json` contains configuration, preflight, markers and final controls.
`analysis.json` contains all before/early/middle/late/after window metrics.
`noise_result.png` plots error RMS, spectra and spectral reductions.
The `noise2_engine_left.wav` and `noise2_engine_right.wav` files are raw
reference/error recordings. `fresh_id_*` preserve identification evidence.
`noise2_engine_guard.json` and `noise2_engine_status.txt` preserve guards and
transport status.

Analyze saved data without hardware:

```bash
/usr/bin/python3 lab/results/2026-10-14_anc_engine2_noise/analyze_noise.py
```

To repeat on hardware, copy `run_noise.py` and `guard_capture.py` into a new
sibling result directory and invoke the copied runner with board/network and
host-audio access. It refuses to overwrite an existing summary. It checks
FXE2/selftest, performs fresh identification at the same probe gain, verifies
75% host master during playback, bounds the ANC interval and stops playback
and mutes the FPGA on exit. Do not interpret a guarded or invalid capture as
an attenuation result.
