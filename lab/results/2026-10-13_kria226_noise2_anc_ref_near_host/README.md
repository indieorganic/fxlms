# Host-noise ANC trial with reference mic near host speaker

The operator moved the reference mic closer to the host noise speaker before
this trial. Board `192.168.2.226` ran `kr260_axil_dma_drain`; UIO names
were mapped from sysfs (`uio5` registers, `uio4` DMA). The same saved
`host_noise2.wav` stimulus was used as earlier: 300, 440, and 600 Hz tones
plus 180–1000 Hz Gaussian noise at 6% PCM peak. The host speaker stream was
stopped after capture.

With the host noise quiet, a **fresh** 20-second `identify-record` at +0.25
FPGA output gain and 0.5 gains on both inputs passed: 480007 iterations,
nonzero DAC output, zero clipping/faults/recording overflow, and nonzero
`fresh_id_shat.hex`. The fresh coefficients have tap correlation 0.99952
with the previous `id_3_shat.hex` in
`../2026-10-13_kria226_err_mic_path_retest/`. Their magnitude changed
only +0.089 dB at 300 Hz, +0.024 dB at 440 Hz, and -0.017 dB at 600 Hz.
This supports secondary-path stability across the reference-mic move.

The noise preflight had raw ADC peaks 0.196 FS (reference) and 0.107 FS
(error), with one-second AC RMS 0.0576 and 0.0196 FS respectively. Neither
channel clipped. ANC then ran at output gain -0.25 with 0.5 input gains,
while both raw ADC channels were recorded for 3 seconds ANC off, 24 seconds
ANC on, and 3 seconds ANC off. Hardware markers are frames 72003–648010
of 720000 at 24 kHz. Transport completed with zero live faults, recording
overflow, capture drops, and clipped samples; the audio clock remained
locked.

## Error-mic result

Equal two-second windows from the same capture were analyzed with the same
`analyze_noise.m` method as the earlier trials. Positive reduction means
less error-mic sound during ANC.

| Error-mic measure | Early ANC | Mid ANC | Late ANC |
|---|---:|---:|---:|
| AC RMS reduction versus initial ANC-off | +1.89 dB | +0.95 dB | **-1.10 dB** |

The late-window error-mic AC RMS rose from 0.01950 FS ANC-off to 0.02213 FS
ANC-on. The reference-mic AC RMS was 0.05710 FS before and 0.05785 FS
late (+0.11 dB); the final ANC-off error baseline was only +0.012 dB
relative to the initial one. The error rise therefore did not track a
similar host-source level rise in this capture.

| Late ANC spectral metric | Reduction |
|---|---:|
| 300 Hz ±5 Hz | +16.98 dB |
| 440 Hz ±5 Hz | +4.55 dB |
| 600 Hz ±5 Hz | -2.87 dB |
| Total injected 180–1000 Hz band | -1.97 dB |
| Injected 180–1000 Hz band excluding the three tone bands | **-11.30 dB** |
| All non-tone energy, 20 Hz–Nyquist | -3.60 dB |

The controller substantially reduced 300 Hz, but increased the injected
broadband component and total error in the intended band late in the run.
The injected non-tone RMS rose from 0.00455 to 0.01673 FS while the
reference non-tone RMS changed from 0.01866 to 0.01742 FS. The final
ANC-off non-tone error level returned to 0.00431 FS. This is a **single
diagnostic trial**, not a broadband ANC pass or proof of why the adaptive
filter's late behavior worsened.

For context, the earlier noise trial after the previous reference-mic move
had -0.51 dB late AC RMS reduction and -2.85 dB non-tone reduction.
The new reference position, fresh identification, and acoustic conditions
are not isolated variables across those two runs, so that comparison does
not establish the causal effect of moving the mic.

`analysis.json`/`analysis.png` contain the five-window RMS and spectrum
analysis; `band_analysis.json` separately limits the metric to the
injected band. `capture.json`, raw WAVs, fresh `shat`, markers,
`run_trial.py`, `analyze_noise.m`, `analyze_band.py`, and command logs
provide the reproduction record.
