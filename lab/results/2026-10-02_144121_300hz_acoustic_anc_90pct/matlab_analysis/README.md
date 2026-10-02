# Recorded-data investigation: 300 Hz after reboot, 90% output gain

The saved microphone recordings and identification coefficients do not describe
a consistent secondary path. The strongest current lead is an inaccurate or
non-repeatable identification/phase relationship between the ANC speaker and
error microphone. This is evidence of a path-model mismatch, not proof of a
specific wiring, timing, or RTL defect.

## Inputs and method

Primary capture: this directory's parent (300 Hz, after reboot). Comparison:
`../2026-10-02_142749_440hz_acoustic_anc_90pct` relative to the capture
directory. Both use 0.5 reference/error input gains, +0.9 identification output,
-0.9 live output, and 3 s off / 12 s on / 3 s off.

MATLAB loads both raw Q1.23 WAV channels, the exact 750 saved `shat` taps, and
the hardware ANC frame markers. It reproduces input scaling and controller
arithmetic. Two analyses are kept separate:

- Closed loop: assume the effective physical plant equals `shat`; estimate
  the primary tone from the ANC-off reference/error relationship.
- Recorded-input replay: drive the controller with the measured reference and
  error samples, then predict the acoustic response using `shat`. This is a
  consistency check, not an independent closed-loop experiment.

The identified effective plant already includes the identification DAC gain
and error input gain. Those gains are not applied a second time. The model
assumes one additional causal sample of delay and zero controller history.
No actual DAC-command recording is available.

## Results

Positive numbers below mean reduction; negative numbers mean amplification.

| Metric | 300 Hz | 440 Hz |
|---|---:|---:|
| Hardware tone reduction, pre-off to late-on | -1.23 dB | +2.33 dB |
| MATLAB closed-loop reduction, plant = shat | +0.94 dB | +0.55 dB |
| Recorded-input replay reduction, plant = shat | +0.93 dB | +0.51 dB |
| Post-off tone change relative to pre-off | +0.074 dB | -1.59 dB |
| Effective shat magnitude at fitted tone frequency | 0.06048 | 0.04311 |
| Effective shat phase | -42.47 degrees | +6.65 degrees |
| Replayed controller peak, full-scale fraction | 0.06781 | 0.02413 |
| Replayed DAC peak after 90% gain, estimated | 0.06103 | 0.02171 |
| Raw mic clipped samples, both channels | 0 | 0 |
| Simulated controller saturated samples | 0 | 0 |

The 300 Hz before/after baseline is stable, and its error rises while ANC is
enabled and returns when ANC stops. This supports real reinforcement of the
tone. At 440 Hz, baseline drift accounts for much of the apparent reduction;
late-on is only 0.74 dB below post-off.

**90% is an output multiplier, not a 90%-full-scale transmitted tone.** The
replayed controller uses only a small fraction of the available DAC range.
These recordings do not support microphone clipping or controller saturation
as the explanation. Increasing speaker gain alone does not correct phase.

## Path inconsistency

For the 300 Hz recording, reconciling replayed output with the measured error
requires an effective response about **2.88 times shat, with +143.3 degrees
relative phase**. This result assumes the baseline primary path remains valid
and that replay reconstructs the actual board command. It is inferred, not an
independent plant measurement. Such a phase discrepancy is consistent with
reinforcement instead of cancellation. It does not establish reversed wiring;
at one frequency, polarity, delay, and model error can be confounded.

Changing the assumed extra delay from 0 to 8 samples does not resolve the
300 Hz discrepancy: the predicted error remains about 2 dB below the measured
error. Larger delays or wrapper timing have not been ruled out.

Three successive 300 Hz identifications at the same +0.9 output and 0.5 input
gains give these responses at nominal 300 Hz:

| Run | Magnitude | Phase |
|---|---:|---:|
| 14:31:04 | 0.08388 | +89.36 degrees |
| 14:32:32 | 0.04865 | +107.60 degrees |
| 14:41:21, after reboot | 0.06046 | -42.52 degrees |

The first two subsequent live captures faulted; their identification stages
completed without a reported fault. A successful identification command is
therefore insufficient evidence of a repeatable acoustic estimate. These
data do not distinguish inadequate probe SNR, acoustic changes, identification
convergence, and ID/live timing differences.

The separate 440 Hz speaker probe at 14:13 estimates a raw physical magnitude
of 0.21983. Converted to +0.9 DAC and 0.5 error gain, that is 0.09893, versus
0.04311 from the 14:27 shat (a factor of 2.29). The probe had a sticky playback
underflow flag and was not phase-aligned, so this is supporting amplitude
evidence only. There is no independent 300 Hz probe for this setup. Earlier
October 1 path measurements are not substituted for the adjusted setup.

## Controller RTL cross-check

The existing Verilator core replay executable processed all **288,008**
300 Hz ANC-on input pairs with the saved shat. Every controller output matched
MATLAB exactly: **zero mismatches**, maximum **2628 core cycles** per sample.
The log is `../difference_investigation/rtl_replay.log`. The harness source is
`lab/results/2026-10-01_154021_440hz_acoustic_anc_rec2/difference_investigation/replay_core.cpp`.

This checks controller arithmetic against RTL, not the live wrapper, CDC,
ADC/DAC alignment, actual board output, or acoustic path. It does not resolve
the intermittent timeout or prove that the physical board emitted the replayed
command sequence.

```bash
/tmp/fxlms_recorded_core_replay/Vanc_fxlms_24k_bram \
  lab/results/2026-10-02_144121_300hz_acoustic_anc_90pct/difference_investigation
```

## Next hardware measurements

1. Fix speaker/microphone positions and analog gains. With the host silent,
   capture a known ANC-speaker probe and background noise to measure probe
   SNR at err_mic. A higher identification probe level is useful only if it
   improves SNR without clipping or speaker distortion.
2. Repeat identification several times under unchanged conditions and compare
   the complex responses at both 300 and 440 Hz before enabling adaptation.
3. Capture the actual DAC command synchronously with both ADC channels during
   an adaptation-disabled probe. Measure gain and phase through the live
   signal path; compare its delay/polarity with identification. This is needed
   to distinguish acoustic-model error from wrapper timing or sign errors.
4. Validate fixed-amplitude, fixed-phase cancellation at a low level before
   another adaptive run. Keep before/after ANC-off baselines to detect drift.

The previous live_faults=0x4 events are separate invalid captures. This
successful recording cannot establish their cause or show that reboot fixed
the intermittent fault permanently.

## Reproduction and artifacts

From the repository root, in MATLAB:

```matlab
addpath('matlab');
p = fullfile(pwd,'lab','results','2026-10-02_144121_300hz_acoustic_anc_90pct');
analyze_acoustic_anc_trial(p);
investigate_acoustic_anc_difference(p);
p = fullfile(pwd,'lab','results','2026-10-02_142749_440hz_acoustic_anc_90pct');
analyze_acoustic_anc_trial(p);
investigate_acoustic_anc_difference(p);
```

`report.json`, `analysis.mat`, and `comparison.png` contain the MATLAB outputs.
`identification_comparison.json` contains the multi-run FIR responses.
`../difference_investigation/path_comparison.json` contains the inferred path
and delay sweep; its binary vectors support independent controller RTL replay.
