# Host versus ANC speaker amplitude — 2026-10-02

Played 10 seconds of 440 Hz at 6% digital peak on the board I2S TX with host playback off and ANC adaptation disabled. This duration fits wav-loopback's 4 MiB DMA buffer allocation. Captured 10.3 seconds, retrieved both raw 24-bit/24 kHz microphones, and compared equal steady windows (2–8 seconds) against the latest 30-second host test at the same 6% digital amplitude. Speaker/mic hardware settings are assumed unchanged between captures. Equal digital percentages are not calibrated acoustic levels.

| Error microphone metric | Host speaker | ANC speaker (I2S TX) |
|---|---:|---:|
| Raw peak, 2–8 s | -23.72 dBFS | -25.13 dBFS |
| RMS, 2–8 s | -32.94 dBFS | -37.83 dBFS |
| 440 Hz amplitude, median 1 s fits | -30.73 dBFS | -37.60 dBFS |
| Clipped samples, full capture | 0 | 0 |

The ANC speaker's 440 Hz response at the error mic is 6.87 dB lower (0.454 times host amplitude) for equal 6% digital drive. Raw peaks include other noise, so they are not the cancellation amplitude criterion. Assuming linear operation, matching the host tone needs about 2.20 times the tested DAC drive: **13.23% DAC peak**. With the previous live output gain magnitude 0.25, the controller would need approximately 0.529 full-scale peak, below its saturation limit. The estimated margin against that output ceiling is 5.53 dB. This supports amplitude feasibility but does not establish achieved cancellation or linearity at the higher level.

At the reference mic, the ANC speaker tone was about 33.46 dB below the host tone, a favorable indication of low acoustic feedback at this frequency/geometry. That is not an attempt to cancel at the reference mic; the cancellation target is the error mic.

No record overflow or live fault occurred. The sticky WAV playback-underflow flag was set, with its time unknown. The six steady error-mic tone fits ranged 0.01307–0.01345 full-scale amplitude, supporting a stable measured segment; the flag still limits precision. Absolute phase is not aligned across these separate recordings. Reidentify the secondary path following the mic-gain changes and verify phase/opposition before an ANC trial. Do not assume equal raw peaks imply cancellation.

Playback is stopped. `path_left.wav` is ref_mic, `path_right.wav` is err_mic; `path_probe.wav` is the generated stereo I2S stimulus. Exact windows, per-second measurements and calculations are in comparison.json.
