# Shared ANC implementation and acoustic retry — 2026-10-14

Implemented the revised Aurras/anc-engine review plan and deployed the separate
FXE3 candidate to **192.168.2.226**. Both microphone inputs responded after the
user's microphone update. Testing is complete; host playback is stopped and the
board's final audio controls were disabled, gain zero, mute asserted.

## Acoustic result

All **18 trials** were valid: three repetitions of each stimulus for each core,
alternating controller order. No raw clipping, guard trips, recording overflow,
transport faults, or monitored host-volume deviations occurred. Valid capture
does not imply a performance pass.

Positive reduction means quieter at the error microphone. Values are median
(minimum–maximum), in dB. Tone rows measure the injected tone; the mixed-noise
row measures total AC RMS.

| Stimulus | anc-engine | Calibrated Aurras |
|---|---:|---:|
| 200 Hz | 29.28 (28.99–31.21) | 1.31 (1.25–1.34) |
| 500 Hz | 32.04 (30.11–33.03) | −2.28 (−2.47–−2.13) |
| Mixed noise | 6.19 (5.77–6.46) | 1.64 (1.43–1.65) |

![Median reduction and repetition ranges](acoustic/comparison.png)

Engine passed the predeclared performance targets in all nine trials. Aurras
passed the mixed-noise target but failed both tone targets; its 500 Hz output
increased the error. It is not accepted as a general replacement.

Mixed noise combines 300/440/600 Hz tones with 180–1000 Hz Gaussian noise.
Excluding only those injected tones (±5 Hz), median reductions were **−0.07 dB
for engine and −0.46 dB for Aurras**. Neither shows reliable broadband-noise
improvement. Use `analysis.json`'s `injected_non_tone` values for this conclusion;
the original runner's `noise_only` field also excludes monitored 200/500 Hz bins.

Off-baseline recovery varied by up to 1.03 dB in the Aurras 500 Hz trials,
limiting absolute precision. Reference-level changes were below 0.21 dB.
Fresh calibration and the changed microphone setup prevent attributing differences
from earlier engine results to an algorithm improvement: the deployed engine
adaptation objective remains FXE2 objective 0.

## Conditions and calibration

- Host volume 75%, applied **after** opening playback and monitored every 0.4 s.
  Stream startup had changed volume during preparation; those attempts are retained.
- 200/500 Hz stereo tones at 6% PCM peak; identical saved `noise2` excitation.
- Both cores: reference/error input gains 0.5/0.5, output gain +0.015625
  (131072 Q23), limiter 65536. Largest observed DAC peak: 32908 Q23.
- ANC duration: 12 s for tones, 24 s for noise, with 3 s off before and after.
  Analysis uses equal settled 2 s windows. Targets: ≥3 dB tone reduction,
  ≥1 dB mixed-noise AC RMS reduction, ≤1 dB growth at 4–12 kHz.
- Engine uses fresh error-path identification, ID gain +0.03125, ID error gain
  0.5, and mu 24576. Aurras uses the calibrated 750-tap causal FIR and manifest.

`calibration/` contains fresh error and reference feedback path identification,
independent training/validation noise captures, and constrained causal fits.
The initial fit with constraints applied afterward failed the 1 dB model gate
and is preserved under `initial_conservative_fit/`. ADMM applies constraints
inside the fit; the 128/750-tap candidates predicted 1.06/1.59 dB held-out
reduction. The 750-tap candidate was selected. Its feedback bound was 0.494
against the 0.5 limit, including the specified uncertainty factor. These are
finite-iteration feasible model predictions, not an optimality claim or an
independent physical validation of the identified paths.

## Implementation and verification

See [the FXE3 interface and workflow](../../../docs/shared_anc_fxe3.md).
Changes include strict signed gain validation, typed coefficient contracts,
actual coefficient-bank readback, shared Aurras/engine error guards, preservation
of invalid captures and per-frame markers, reference feedback identification,
optional controller/DAC output snapshots, and causal constrained fitting.
Output snapshots replace raw microphone channels; they are not four-channel
simultaneous capture. Two alternative engine objectives remain simulation-only
parameters. Leakage, adaptation freezing and automatic mu scheduling were not
promoted.

Verification evidence retained here:

- `rtl_regression.txt`: unit regression, actual combined-top ownership/readback/
  guard/trace tests, REC2 transport, legacy Phase4 and live SHAT persistence.
- `objective1_rtl.txt`, `objective2_rtl.txt`: 42,600 samples per alternative,
  bit-exact C/RTL agreement, maximum 2059 clocks.
- `objective_robustness.json`: 108 synthetic cases across objectives, mu values,
  path errors, feedback and limiting. Alternatives remain sensitive to mu/path
  errors; this model is not independent acoustic evidence.
- `host_config.txt`, `aarch64_config.txt`, `calibration_unit.txt`,
  `matlab_wrappers.txt`: configuration checks, device builds and fitting wrappers.
- Board validation: selftest, bit-exact 48,000-frame Phase4, silent captures on
  all three cores, 720,000-frame/30-second capture, engine live and output trace.
- `capture_preservation.txt`: injected marker fragmentation returned failure
  status 4 while preserving all 216,000 frames and their markers. Transport was
  valid; marker validity failed as intended. Do not treat it as attenuation data.

Final app: `kr260_axil_dma_engine3`; tool:
`/home/ubuntu/kr260_axil_dma/engine3_test/kr260_anc_tool`.
Registers `/dev/uio5`, DMA `/dev/uio4` at testing; rediscover after reload.
Bitstream SHA-256:
`ee7b38cb54c322aff4e1156fd73ef4ef3b3e4e325c66832461120d9c26c771ab`.
Setup/hold slack: 1.351/0.012 ns. Resources: 18159 LUT, 14449 registers,
16 BRAM tiles, 53 DSP. The bundle manifest records matching sources and XSA.
`initial_candidate/` retains evidence from the earlier image before the
in-flight controller response ownership correction; root validation is final-image
evidence. Earlier FPGA bundles remain available.

## Reproduction

From the repository root, offline analysis can be rerun without hardware:

```bash
/usr/bin/python3 lab/results/2026-10-14_shared_anc/acoustic/analyze_comparison.py
```

`calibration/fit_paths.py` regenerates fits from the saved paths and WAVs.
`deploy_board.py`, `validate_board.py`, `aarch64_tools.py`, and
`test_capture_preservation.py` reproduce deployment and hardware checks.
`calibration/capture_paths.py` and `acoustic/run_comparison.py` operate real
speakers and the board; inspect their fixed gains and paths first. Preserve this
evidence directory and use a fresh result directory for a new acoustic run.
The comparison script refuses to overwrite an existing summary; `--resume`
skips completed trials, so resuming this completed run will not repeat tests.
Raw WAVs, marker files, logs and per-trial metrics are retained under `acoustic/`.
`validation_manifest.json` inventories evidence hashes. No commit was made.
