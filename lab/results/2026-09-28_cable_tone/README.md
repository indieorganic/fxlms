# 300 Hz host audio closed loop test, 2026-09-28

## Setup

- Board: KR260 `192.168.2.224`, combined `kr260_axil_dma_gain` app and `kr260_anc_tool`.
- Host analog output stereo feeds the board I2S RX; board I2S TX feeds host analog input. There are no microphones or speakers in this test.
- The host used one continuous 48 kHz full duplex `parec`/`pacat` stream through identification and ANC. Each stream block was 240 host samples. Restarting the host stream changed loop delay enough to invalidate the identified secondary path.
- In live mode the host sent a 300 Hz reference at 9000/32768 full scale on left and a 300 Hz disturbance at 3600/32768 full scale on right, delayed 30 ms. The host added the captured board output to the right channel. During identification it sent the negative of the captured board output to the right channel; this is the virtual secondary path used for the reported runs.
- FPGA input gains: `--ref-gain 1.6 --err-gain 4`. Raw board input tone amplitudes were approximately 0.02914 reference and 0.01166 error full scale; the gains aligned both to approximately 0.0466 at the ANC core. No clipping was observed. Identification and live output gain: `-g 4194304` (Q1.23, 0.5).
- Identification ran for 30 s. Both successful runs reported nonzero DAC probe peak and zero identification faults. The same stream then stayed open while `live-record` captured 3 s off, 20 or 12 s on, and 3 s off.

## Measurements

The amplitudes below are the 300 Hz Fourier component in the raw board recorded WAVs, normalized to full scale. Each value averages two one-second off windows or four one-second late-on windows. MATLAB independently reproduced the attenuation values from the saved WAVs.

| ANC interval | Error off before | Error late on | Error off after | Tone reduction | Reference off / on |
| --- | ---: | ---: | ---: | ---: | ---: |
| 20 s | 0.0116519974 | 0.00000384076 | 0.011648831 | 69.640 dB | 0.02913126 / 0.02911967 |
| 12 s | 0.0116524317 | 0.000318764 | 0.011647889 | 31.259 dB | 0.02913354 / 0.02911652 |

The off-after values show that the disturbance was still present after ANC was disabled. The reference level stayed essentially constant. These results verify cancellation for this virtual electrical loop and its fixed timing; they do not measure acoustic noise reduction.

## Repeatability limit and fixes

A further 20 s attempt with a continuous host stream stopped with `live_faults=0x4` and `audio_status=0x1`; the fault bit combines process and frame timeout indications. This intermittent fault remains to be diagnosed. Restarting the host audio stream between identification and live operation also produced poor cancellation, so the identified path must be reused only with the same stream timing.

Testing exposed two implementation faults that were fixed before these measurements: `identify` left the DAC muted, so it learned noise while the probe peak was zero; and the 3333-cycle live process timeout was shorter than a measured identification operation (~3822 cycles). `identify` now unmutes the probe and checks the DAC peak, and the timeout is 4096 cycles. The rebuilt combined FPGA app and board tool passed selftest and the identification diagnostic on the KR260.

## Artifacts

- `20s_reference.wav`, `20s_error.wav`, `20s_markers.txt`, `20s_shat.hex`: 20 s ANC run.
- `12s_reference.wav`, `12s_error.wav`, `12s_markers.txt`, `12s_shat.hex`: 12 s ANC run.
- WAV files are 24 kHz, 32-bit PCM board recordings. Marker files give the ANC start and stop sample frames.
- `12s_anc_result.png` visualizes the 12 s recording. It was generated with `lab/scripts/host_scripts/plot_cable_tone_anc.py` using the three `12s_*` input files.
