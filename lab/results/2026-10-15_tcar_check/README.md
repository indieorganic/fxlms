# TCAR source and microphone setup test — 2026-10-15

## Outcome

TCAR was downloaded as one complete mono channel and tested on the host speaker. The current error-microphone setup did not pass the source-detectability check. No ANC core comparison was run, and no attenuation result is claimed. The user is changing the error microphone back; wait for their update before further acoustic tests.

## Source and settings

- Original: DEMAND TCAR/ch08.wav, 48 kHz, 300.004 seconds. ZIP member CRC verified; full archive not downloaded. Attribution, license, hashes and download scope: [source/ATTRIBUTION.md](source/ATTRIBUTION.md).
- Playback: first 45 seconds, mono 24 kHz, 6% digital peak, 50 ms fades.
- Unfiltered excerpt: 38.84% of energy below 20 Hz; 59.92% at 20–80 Hz; only 0.0918% at 180–1000 Hz.
- Second variant: explicitly filtered to 180–1000 Hz, then normalized to the same 6% peak. This changes the source spectrum substantially.
- Host analog speaker sink at verified 75%; stream unity. Physical speaker controls unchanged.
- Board 192.168.2.226, FXE3, registers /dev/uio5, DMA /dev/uio4; input gains 0.5/0.5. Raw ADC capture is not digitally gain-scaled.
- Each variant: 5 s quiet, then two 10 s dual-mic recordings during continuous playback; ANC disabled.

## Measured levels

Rise is playback band RMS relative to the separate quiet capture, not an isolated source SNR. TCAR varies naturally between windows.

| Variant | Mic | Peak (% FS), runs 1 / 2 | RMS (% FS), runs 1 / 2 | 180–1000 Hz rise above quiet (dB), runs 1 / 2 |
|---|---|---|---|---|
| Unfiltered | Reference | 35.25 / 34.66 | 4.12 / 4.23 | 0.09 / 0.14 |
| Unfiltered | Error | 24.82 / 23.34 | 2.82 / 2.88 | 0.09 / 0.13 |
| 180–1000 Hz filtered | Reference | 36.26 / 43.17 | 5.14 / 5.81 | 2.72 / 3.91 |
| 180–1000 Hz filtered | Error | 26.16 / 26.08 | 2.88 / 2.97 | 0.41 / 0.69 |

No clipped samples, recording overflows, live faults or host-volume changes were observed. Final board controls were enable=0, gain=0, mute=1. Both input gains remain 0.5.

## Interpretation

The unfiltered excerpt barely changes either mic in the test band. The filtered excerpt produces a clear reference-mic response, but the error-mic response remains weak relative to its quiet background. Increasing digital microphone gain would amplify both source and background. Recheck after the user restores the error microphone.

Automatic source alignment failed its quality checks for both variants. `analysis.json` marks the source transfer invalid; no source coherence, phase or clock-drift result is accepted. Chunk offsets and fitted slopes are diagnostic failed-fit values, not physical measurements. Direct simultaneous ref/error statistics may include common background and do not establish source predictability or acoustic preview.

## Files and reproduction

- `prepare.py`: verify/extract the downloaded archive prefix and regenerate the unfiltered playback WAV.
- `capture.py`: ANC-off host playback and dual-mic capture. Refuses to overwrite an existing capture.
- `analyze.py`: levels, quiet comparison, alignment checks and plots.
- `bandlimited/prepare.py`, `capture.py`, `analyze.py`: corresponding filtered-source experiment.
- `source.wav`: unfiltered prepared playback; `bandlimited/source.wav`: filtered playback.
- `quiet_*.wav`, `noise1_*.wav`, `noise2_*.wav`: raw 24-bit microphone recordings in each variant directory.
- `mic_analysis.png` and `bandlimited/mic_analysis.png`: spectra and microphone plots. Invalid source-transfer curves are intentionally omitted.
- `capture.json`, `analysis.json`, status logs: settings, measurements and board state.

Run preparation/analysis with `/usr/bin/python3`. For a new physical test, use a fresh result directory, preserve the correct repository root in the capture script, and wait for the user to confirm the microphone change is complete. Hardware capture needs network and host-audio access. Do not reuse the old secondary-path calibration after moving or replacing the error mic.

No commit was made.
