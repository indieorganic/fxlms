# FxLMS noise2 comparison — historical −0.25 gain

Repeated the anc-engine noise test on legacy FxLMS mode 2, using the loaded
FXE2 combined image on 192.168.2.226. Same saved noise2 WAV (300/440/600 Hz
plus 180–1000 Hz Gaussian noise), 6% PCM peak, verified 75% host master,
0.5/0.5 input gains, fresh 20-second identification at +0.03125, and planned
3 s off / 24 s ANC / 3 s off capture.

FxLMS used its historical **−0.25** output gain, rather than anc-engine's
+0.015625. Both used the 65536-Q23 DAC limiter and the external 58982-Q23 peak
guard. The FXE2 raw-error hardware guard is engine-only and does not protect
mode 2; it was not claimed as FxLMS protection.

## Invalid result: guard trip

The external guard tripped at **9.81 seconds after command start**, roughly
6.8 seconds into ANC, with maximum observed DAC peak **62577 Q23**. It latched
output gain zero and mute. The tool subsequently rejected the recording with
`live-record marker missing, fragmented, or lacks baseline` and did not save
ANC WAVs. No attenuation number is available; ADC clipping during the ANC
interval cannot be checked from this rejected capture.

The final hardware status reported zero live faults, recording overflow and
capture drops, with clock locked. The board was left audio-disabled, gain-zero
and muted; host playback stopped. Identification and preflight WAVs remain
available and were unclipped.

The same test was retried at **−0.015625**, matching anc-engine's output-gain
magnitude while preserving FxLMS polarity and output limits. That separate
result is in [the matched-gain directory](../2026-10-14_fxlms_noise_matched_gain/README.md).

`run_noise.py` and `guard_capture.py` preserve this attempt's procedure.
`summary.json`, `analysis.json`, `noise2_fxlms_guard.json`, capture/status logs
and fresh identification/preflight recordings preserve the failure evidence.
