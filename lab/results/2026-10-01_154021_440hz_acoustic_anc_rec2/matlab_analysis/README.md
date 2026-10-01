# MATLAB comparison of 440 Hz acoustic ANC trial

Run `analyze_acoustic_anc_trial(capture_dir)` from MATLAB with `matlab/` on the path. Actual execution completed successfully; see analysis.log, report.json, analysis.mat and comparison.png. Input and source fingerprints are in source_sha256.json.

## Results

| Comparison | Error-mic tone reduction vs measured pre-ANC baseline |
|---|---:|
| Hardware recording | 2.66 dB |
| Q1.23 closed-loop model | 46.36 dB |
| Recorded-input controller replay through assumed plant | -5.95 dB (increase) |

The replay's late predicted error tone is 8.61 dB above the measured tone, with a 166.22 degree phase discrepancy. Neither model agrees quantitatively with the hardware result. The fixed-point controller outputs did not saturate in either simulation (closed-loop peak 0.1721; replay peak 0.4290 of full scale).

MATLAB independently reproduces the Python measurement: raw error RMS increases 0.17 dB. A frequency fit gives 439.983604 Hz; using that frequency gives 2.6586 dB reduction, essentially the same as the nominal 440 Hz measurement. Six raw error samples clip outside the compared windows; the overall trial fails the no-clipping acoustic criterion.

## Method and limits

Use the actual continuous ANC marker interval (287850 samples, 11.99375 nominal seconds), 750 loaded path coefficients, 1050 controller taps, MU=280, and Q1.23 saturation/truncation. Both raw microphone recordings are scaled by the actual Q16.16 input gains of 0.5. The existing phase5_live_reference supplies the closed-loop simulation. Its effective plant is assumed equal to shat, which already includes the +0.25 identification DAC gain and error input gain. Reversed -0.25 live output therefore corresponds to subtracting this effective response; those gains are not applied a second time.

Estimate the primary tone transfer only from ANC-off data and apply it to half-second reference tone fits to construct a narrowband disturbance. The closed-loop model does not feed measured ANC-on error back as an independent disturbance. Separately replay the actual scaled reference/error samples through the fixed-point controller, then apply a floating-point FIR acoustic response from shat. This second comparison is a consistency test, not an independent closed-loop prediction.

The acoustic plant is not independently measured, DAC samples are absent, exact controller/ADC alignment is unknown, and the measured reference may contain antinoise feedback. One additional causal sample delay and zero controller history at enable are assumed. The existing reference also approximates settled output gain with Q1.23 unity. Consequently the large disagreement cannot by itself establish a hardware arithmetic or sign bug. The ideal narrowband model cannot predict the observed broadband RMS.

The next discriminating measurement is synchronized controller/DAC output plus microphone capture, and an independent secondary-path measurement at the same gains; then verify sample timing and arithmetic against RTL simulation. Do not tune sign or gain solely to force agreement with this assumed-plant model.

## Follow-up

The subsequent [difference investigation](../difference_investigation/README.md) verified all 287850 replayed core outputs against RTL and independently measured a much smaller physical path gain. Updating only the simulated plant gain gives 3.41 dB predicted reduction, versus 2.66 dB hardware; measured-input replay gives 2.73 dB. The original results above intentionally retain their original plant=shat assumption.
