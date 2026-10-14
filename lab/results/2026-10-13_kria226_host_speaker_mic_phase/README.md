# Host-speaker reference/error microphone level and phase test

The host analog speaker played a 10-second, 440 Hz stereo WAV at 0.06 PCM
full-scale peak and unity playback-stream volume. The KR260 at
`192.168.2.226` simultaneously recorded 12 seconds of raw 24 kHz,
24-bit ADC data: left is `ref_mic.wav`, right is `err_mic.wav`. ANC was
disabled. Host playback and board recording started independently, but the
two ADC channels are sample-synchronized. The actual UIO mapping was
discovered by name: registers `/dev/uio5`, DMA `/dev/uio4`.

Equal one-second windows at capture seconds 1–8 had a stable tone on both
channels. `analyze.py` projects both raw signals onto 440 Hz using the
same sample indices, so their complex ratio gives the relative phase
without needing host/board start synchronization.

| Measure | Reference mic | Error mic | Error relative to reference |
|---|---:|---:|---:|
| Mean coherent 440 Hz peak amplitude | 0.08650 FS | 0.04185 FS | -6.307 dB |
| Maximum raw sample in steady windows | 0.15776 FS | 0.10743 FS | -3.337 dB |
| Raw RMS in steady windows | 0.06328 FS | 0.03301 FS | -5.65 dB |
| Clipped samples, whole capture | 0 | 0 | — |
| 440 Hz relative phase | — | — | -64.00° (error lags) |

Across the eight windows, the relative tone-level standard deviation was
0.020 dB and the relative-phase standard deviation was 0.139°. At 440 Hz,
-64° corresponds to 0.404 ms of lag **modulo the 2.273 ms tone period**.
This single-tone phase does not determine absolute acoustic or electronic
delay. The raw sample peaks include room/device noise and transients, so
the coherent tone peaks are the appropriate comparison for the host tone.

The earlier host-speaker capture had almost identical microphone signals;
this capture shows a clear level and phase difference in the current
setup. It does not by itself establish which physical placement or wiring
change caused the difference. The board status after capture showed a
locked audio clock, zero live faults, recording overflow, and capture
drops. Host playback completed and ANC remained off.

`analysis.json` contains all one-second measurements;
`host_mic_level_phase.png` plots synchronized samples and window-level
results. `run_capture.py`, `analyze.py`, the stimulus WAV, raw ADC WAVs,
metadata, and command logs reproduce the test.
