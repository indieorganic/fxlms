# Path identification on 192.168.1.138

Board hostname kria, verified kr260_axil_dma_drain image. Digital broadband probe gain +4194304 Q1.23 (50%); software reference/error gains 0.5. Host muted during identification and prior mute state restored afterward.

Captured 3 seconds baseline, 20 seconds identification, 3 seconds trailing baseline: 624000 frames/channel, 24 kHz, 24-bit. Left = ref_mic; right = err_mic. ID_RECORD_PASS: 480003 iterations. Zero live faults, recording overflow, and capture drops. Output disabled afterward.

- Reference peak 0.149457 FS; clipped samples 0.
- Error peak 0.091303 FS; clipped samples 0.
- SHAT: 750 taps; 750 nonzero.
- Complete/unclipped capture gate: True.

No ANC attenuation test or independent secondary-path validation performed. See id_1_shat.hex, both microphone WAVs, quality.json, and session.txt.
