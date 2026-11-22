# Why FxLMS does not adapt on ANC3 — 2026-11-21

This is an offline analysis of the recorded mic WAVs from `../2026-11-21_anc3_random_noise/`
against the RTL update arithmetic. No board or RTL changes were made. `investigate.py` →
`results.json` reproduces every number below.

## Root cause: the step size is fixed and far too small for real mic levels, and the update truncates to a dead zone

RTL (`kr260_dma/fpga/rtl/anc_fxlms_24k_bram.sv`, `ANC_UPDATE`):

    w[k] += sat24( (MU_ANC_Q23 * sat24((e * xf[k]) >>> 23)) >>> 23 ),   MU_ANC_Q23 = 280 (≈3.3e-5)

`MU_ANC_Q23` is a synthesis parameter with no runtime register or normalization.
Both `>>>` are floor shifts and the weights are plain 24-bit Q23.

1. **Signal levels are about 25 dB below the design point.** The MATLAB bit-true vectors
   that set `mu` have x at 19.7% FS and d at 55.7% FS RMS. On the board, with the reference
   gain at 1.0 and the error gain at 0.75, x is at **1.3% FS** and e at **0.71% FS**. The filtered
   reference xf is at about 0.47% FS.
2. **Every update is 0 or −1 LSB.** A nonzero update needs |(e·xf)>>>23| ≥
   2^23/280 = **29,959**. The measured median is about 100 and the 99.9th percentile is about 1,950.
   The ideal (unquantized) update is about 0.01 LSB per sample RMS. The floor shift turns every
   negative product into −1 and every positive one into 0, so the measured
   distribution is **0: 59–60%, −1: 40–42%**.
3. **The weights therefore drift down instead of adapting.** Each tap falls by
   about 0.41 LSB per sample, regardless of whether that reduces the error. After 23 s every one of the 1050
   taps is about −0.033. The controller becomes a uniform boxcar of the reference, and its
   output grows linearly with time and never settles.
4. **The hardware confirms the drift model.** Simulating this drift on the recorded
   signals predicts a DAC peak of about **9,000 Q23** after 23 s of ANC (−131072 gain). The external guard
   recorded **9,777 Q23** for that capture. The ±65536 trials in
   `../2026-11-21_fxlms_gain_polarity/` peaked at about half that (4,675–6,153),
   consistent with the output scaling linearly with gain. The drift ignores the plant sign, which
   is why neither polarity helped.
5. **Even exact arithmetic would be too slow.** With this mu and xf power, the LMS
   time constant is about **7.5 hours**. Higher-precision weights alone would remove the bias
   but would not converge within a 24 s run.

The other cores don't have this problem: anc-engine uses a normalized update, and
reference-only is a fixed FIR.

## Polarity

The core uses `w += mu·e·xf`, which converges only when the real controller-to-error
path is −SHAT. SHAT is identified with the probe at output gain +131072, so FxLMS
needs a **negative** live output gain. −131072 is the correct sign, and the positive
trials adapted in the wrong direction. That made no difference here, because the dead
zone dominates.

## What is achievable

Reference/error magnitude-squared coherence in 180–1000 Hz is about 0.71 with the current
placement. That limits even an ideal non-causal Wiener filter to about **6.0 dB**
(r1_off0 5.97 dB, r2_off2 6.06 dB). Reference-only's +2.0 dB is a third of that ceiling.

## Fix options (not implemented)

| Option | Change | Effect |
|---|---|---|
| A. Normalized step (NLMS), like engine/the MATLAB variant | RTL: divide by running xf power | Level-independent convergence; the most robust option |
| B. Runtime mu register + wider weight accumulator (e.g. Q23 + 16 fraction bits, rounding) | RTL + tool | Removes the dead zone and bias; mu tunable on board |
| C. Raise input gains only | registers | Not sufficient: even the 16× maximum leaves most updates in the dead zone and risks clipping |

Options A and B change shipped RTL. They need a bit-true MATLAB update, an RTL regression
(Phase4 vectors will change unless the old mode is preserved), a Vivado build, a new
image, and board validation.

## Caveats

xf per-term flooring is approximated by flooring the float convolution, and the drift
prediction uses the recorded (closed-loop) error. Both are open-loop estimates, but
they match the observed DAC level within about 8%. No RTL simulation was run for this
analysis. The arithmetic was read directly from the RTL, which matches the MATLAB model
bit-exactly in Phase4.
