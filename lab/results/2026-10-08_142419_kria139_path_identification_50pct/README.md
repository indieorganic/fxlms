# kria139 secondary-path identification, 2026-10-08

Loaded the installed, hash-verified `kr260_axil_dma_drain` image after reboot had selected REC2. Boot default was not changed.

Board: 192.168.1.139. Broadband internal probe, speaker output gain +50%, reference/error input gains 0.5. Host speaker muted during identification and its prior mute state restored afterward.

Recorded 3 seconds baseline, 20 seconds identification, and 3 seconds trailing baseline: 624000 frames/channel at 24 kHz, 24-bit. Left is ref_mic; right is err_mic.

Identification passed with 480005 iterations, zero live faults, zero recording overflow, and zero capture drops. Saved 750 SHAT taps (750 nonzero) in `id_1_shat.hex`.

- Reference peak: 0.036561 FS; clipped samples: 0.
- Error peak: 0.989618 FS; clipped samples: 0.

Capture quality gate (complete and unclipped): True. This is a hardware identification result; acoustic ANC attenuation and model fit have not been evaluated in this run. Output is disabled after capture.
