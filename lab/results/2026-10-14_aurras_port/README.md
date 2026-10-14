# KR260 Aurras fixed-filter port and first comparison (2026-10-14)

## Build and board acceptance

The new combined image adds `CW_MODE=5` for the Aurras-inspired fixed FIR,
while `MODE=2` retains FxLMS. Vivado 2024.2 synthesis, implementation,
bitstream creation and XSA export passed. Timing summary: setup WNS
**1.139 ns**, hold WHS **0.011 ns**, with zero failing endpoints. The
implemented image and bundled `.bit.bin` both have SHA-256
`b3c4d401694d2a2f002770eb06d3924802a603103ae9457fd77458bb1b24c927`.
Bundle: `kr260_dma/fpga/app_axil_dma_aurras/`. Matching hardware platform:
`kr260_dma/fpga/kr260_axil_dma_aurras_top.xsa`.

The image is loaded on **192.168.2.226** as the separate
`kr260_axil_dma_aurras` app; prior firmware bundles were retained. The
matching C tool was compiled on the board at
`~/kr260_axil_dma/aurras_test/kr260_anc_tool`. It reports the new `FXA1`
version (`0x46584131`), and passed self-test, clock check, 513-frame DDR
record, bit-exact Phase4 regression, a 7-second silent mode-5 capture
with contiguous markers, and a silent FxLMS capture with the legacy numeric
marker format. Both live captures had zero live faults and record overflow.
`deployment.json`, `silent_validation.json`, scripts and command logs
provide the reproduction record. The first load attempt did not unload the
old app because the script misread `xmutil listapps`'s `0,` active-slot
syntax; `load.log` records that attempt. The script was corrected, then the
FXA1 load and checks passed.

## Exploratory acoustic comparison

The host played the same saved 45-second, 24 kHz stereo stimulus for each
capture: 300/440/600 Hz tones plus 180–1000 Hz Gaussian noise. A fresh
20-second secondary-path identification completed with zero faults before
playback. Both input gains were 0.5. Each run captured three seconds ANC
off, fourteen seconds on, and three seconds off on the same board and raw
ADC path. The Aurras runs used the 12-sample-delay, 0.1 Q1.23 FIR file and
output gains +0.5 and -0.5. FxLMS used the new `shat` and output gain -0.25.
All runs had zero live faults, record overflow and clipped raw ADC samples.
The host player was stopped after each run.

Positive dB reduction means quieter error-mic sound in equal two-second
windows before ANC and late during ANC:

| Core and polarity | Error AC RMS reduction | 180–1000 Hz non-tone reduction | 300 Hz | 440 Hz | 600 Hz |
|---|---:|---:|---:|---:|---:|
| Aurras fixed delay, +0.5 output gain | **-2.06 dB** | -0.24 dB | -2.08 dB | -2.39 dB | +4.25 dB |
| FxLMS, -0.25 output gain | **+0.17 dB** | +1.29 dB | -3.39 dB | -3.99 dB | -0.39 dB |
| Aurras fixed delay, -0.5 output gain | **-1.60 dB** | -1.71 dB | -4.16 dB | +2.77 dB | +0.78 dB |

The reference-mic AC RMS changed by only +0.065, +0.081 and -0.017 dB,
respectively, between before and late windows. Error-mic levels after ANC
returned close to each run's initial baseline (-0.009, +0.179 and -0.172 dB).
This supports a real output-related change in these captures, although the
source restarts and short runs limit precision. The current raw reference
preflight peak was about 0.08–0.09 FS and error peak 0.27–0.28 FS, different
from the 2026-10-13 trial; these results must not be compared as if acoustic
conditions were unchanged across days.

**What this teaches:** Aurras's simple delayed-reference mode does not
reduce overall sound at the present error mic with either output polarity.
The opposite polarity changes which tones improve, but still raises total
error RMS, so a sign flip alone does not solve its path timing/phase match.
The FxLMS run slightly reduces total error and broadband non-tone energy,
while worsening the three injected tone bands here. The test does not yet
compare the *room-adjusted* Aurras convolution: the fixed `P/S` filter
estimated from the previous baseline had poor causal support with eight
samples of delay, and model-only replay predicted increased error for the
candidate eight- and 100-sample filters. Aurras and FxLMS also used different
controller output levels, so these runs are exploratory, not a controlled
equal-output algorithm ranking. Repeating with a measured, causal FIR and
matched speaker output level is the next useful comparison.

Source data: `acoustic_ab.json`, raw `aurras_*.wav`, `fxlms_*.wav`,
`ab_fresh_id_shat.hex`, `acoustic_analysis.json` and `acoustic_analysis.png`.
Run `run_acoustic_ab.py` for the captures and `analyze_acoustic_ab.m` for the
analysis. `--resume` reuses the already captured identification; add
`--polarity-retry` to capture the opposite Aurras output polarity.
