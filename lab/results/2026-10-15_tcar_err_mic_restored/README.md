# TCAR setup repeat after restoring error microphone — 2026-10-15

## Result

The restored error mic detects TCAR more clearly. Its 180–1000 Hz playback level is 1.99 / 2.94 dB above quiet, versus 0.41 / 0.69 dB with the previous mic. Reference response is nearly unchanged. No clipping or transport faults occurred. This is an ANC-off setup check, not an ANC attenuation measurement.

| Measurement | Previous error mic | Restored error mic |
|---|---:|---:|
| Quiet RMS, % FS | 2.884 | 2.561 |
| Playback RMS, % FS, runs 1 / 2 | 2.884 / 2.970 | 2.933 / 3.244 |
| Maximum playback peak, % FS | 26.16 | 25.52 |
| 180–1000 Hz rise above quiet, dB | 0.41 / 0.69 | 1.99 / 2.94 |
| Clipped samples | 0 | 0 |

Reference peak was 41.50% FS (previously 43.17%). Its band rise was 2.66 / 3.81 dB (previously 2.72 / 3.91 dB).

## Conditions

- Board 192.168.2.226, FXE3; UIO discovered as registers /dev/uio5, DMA /dev/uio4.
- Exact same filtered TCAR WAV as `../2026-10-15_tcar_check/bandlimited/source.wav`, checked byte-for-byte.
- Mono 24 kHz, 180–1000 Hz filter, 6% digital peak, host master verified at 75%, unity stream volume.
- Reference/error input gains both 0.5; captures contain raw ADC samples.
- 5 seconds quiet, then two 10-second dual-mic captures during continuous playback.
- No host volume changes, ADC/DAC faults, recording overflow, capture drops or clipped samples observed.
- Host playback stopped; final board controls enable=0, output gain=0, mute=1. ANC stayed off.

## Interpretation and next step

The error mic change improved detection while the reference response stayed similar. These sequential captures do not isolate microphone sensitivity from positioning or connection changes. The band rise is relative to separate quiet recordings, not a direct isolated-source SNR measurement.

Source timing alignment passed the script's consistency checks for both new recordings. Source/error median coherence is 0.36 / 0.50 in 180–300 Hz, but only 0.027 / 0.040 across the full 180–1000 Hz band. Reference/source coherence is 0.58 / 0.66 in 180–300 Hz. Thus TCAR is principally useful as a low-frequency trial here; it does not yet support a strong broad-band comparison. Low-coherence phase and gain bins should not be interpreted. Previous alignment estimates were rejected and are not compared as physical timing measurements.

Keep current microphone gains: no clipping, with error peak headroom about 11.9 dB. Additional digital mic gain would amplify background as well. Before enabling any ANC core after this mic change, perform fresh secondary-path identification. A next ANC trial should score the demonstrably excited low-frequency band and use matched ANC-off controls because TCAR varies with time.

## Evidence and reproduction

- `capture.py`: hardware capture; refuses overwrite when capture.json exists. Use a fresh result directory for another run.
- `analyze.py`: levels, spectra, alignment, coherence and plots. Run with `/usr/bin/python3`.
- `compare.py`: exact stimulus verification and comparison against the preceding mic setup.
- `analysis.json`, `comparison.json`, `capture.json`, status logs and raw WAVs contain numerical evidence.
- `mic_analysis.png`: plots.
- `provenance.json`: source, processing and licensing metadata.

Source audio: DEMAND, Joachim Thiemann, Nobutaka Ito, Emmanuel Vincent, https://zenodo.org/records/1227121. Audio and its modified playback excerpt are CC BY-SA 3.0: https://creativecommons.org/licenses/by-sa/3.0/. See `../2026-10-15_tcar_check/source/ATTRIBUTION.md` for full download and modification details.

No commit was made.
