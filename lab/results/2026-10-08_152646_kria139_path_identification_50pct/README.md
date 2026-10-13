# Repeated kria139 secondary-path identification

Board: 192.168.1.139; verified `kr260_axil_dma_drain` image. Host speaker muted during identification and prior mute state restored afterward. Broadband internal probe at +50% output gain, reference/error gains 0.5.

3 seconds baseline, 20 seconds identification, 3 seconds trailing baseline; 624000 frames/channel, 24 kHz, 24-bit. Left = ref_mic; right = err_mic. ID_RECORD_PASS: 480000 iterations, zero live faults, recording overflow, or capture drops. Output disabled after capture.

- ref_mic peak 0.526201 FS; 0 clipped samples.
- err_mic peak 0.050937 FS; 0 clipped samples.
- SHAT: 750 taps, 750 nonzero.
- Complete/unclipped capture gate: True.

No ANC attenuation test or offline model-fit assessment was performed in this run. Files: `id_1_shat.hex`, `id_1_left.wav`, `id_1_right.wav`, `id_1_markers.txt`, `quality.json`.
