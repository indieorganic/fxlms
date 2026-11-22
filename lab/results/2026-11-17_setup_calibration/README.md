# Speaker and microphone level calibration — 2026-11-17

Calibration completed on 192.168.2.226 with the existing
`kr260_axil_dma_drain` image (FXL1/REC2). Adaptive ANC remained off.

## Selected settings

- Host speaker master: **50%**, verified repeatedly while streams were open.
- Digital reference gain: **1.0** (Q16 65536).
- Digital error gain: **0.5** (Q16 32768).
- ANC speaker amplifier knob: no change indicated by these bounded measurements.
  At identification output gain **131072 Q23 = 0.015625**, the DAC peak was
  **16384 Q23 = 0.001953125 FS**, below the 58982 external guard.
  This is an identification-probe setting, not a recommended adaptive ANC gain.
- Final board state: mode 0, output gain 0, mute 1; playback stopped.
  The selected input gains remain configured; future tool commands must pass
  these gains explicitly because their defaults may overwrite the registers.

No raw ADC clipping, DAC guard trips or capture faults occurred after DMA
recovery. No hardware microphone-gain adjustment is indicated at the tested
levels. Digital input gain cannot repair analog ADC clipping. These checks do
not certify headroom for arbitrary louder playback or prove ANC attenuation.

## Host speaker and microphone response

The host test was a 440 Hz tone at 0.02 FS PCM peak, tested at 30/40/50% master,
then fresh seeded 180–1000 Hz noise at 0.04 FS peak and 50% master. At 50%,
raw tone RMS was **1.36% FS reference / 2.23% FS error**: the error microphone
received a **4.28 dB stronger** tone. With the selected digital gains, the scaled
error tone is about 1.74 dB below the reference tone; exact equalization is not
required for this check.

The noise measurement includes ambient/electrical noise. Quiet levels are
nonzero and the error channel has a recurring startup transient (about
0.35–0.39 FS peak); settled peaks are much lower. The report separates the
first second of ordinary recordings from settled measurements. Startup
transients should be excluded from acoustic performance windows.

## ANC speaker response

Three eight-second identification probes used gains 32768, 65536 and 131072,
with three-second quiet windows before and after. Actual DAC peaks were
4096, 8192 and 16384 Q23. The settled error-mic RMS increased with probe level;
at the largest probe its RMS was 2.45% FS and peak 10.21% FS. The reference
response remained near its quiet background. The ANC speaker reaches the
error mic, but these short level probes do not establish a precise
speaker-to-reference feedback model. Saved SHAT files are diagnostic and are
not promoted as validated controller calibration.

## Raw ADC measurements

Cells show settled AC RMS / peak as a percentage of full scale. Ordinary
captures exclude the first second; identification uses seconds 4–10.

| Capture | Reference RMS / peak | Error RMS / peak |
|---|---:|---:|
| quiet_before | 0.965% / 3.21% | 0.778% / 3.36% |
| host_tone_30 | 1.006% / 3.42% | 0.937% / 3.67% |
| host_tone_40 | 1.184% / 3.89% | 1.389% / 5.32% |
| host_tone_50 | 1.676% / 4.89% | 2.367% / 6.17% |
| host_noise | 1.332% / 5.45% | 1.312% / 5.54% |
| anc_speaker_32768 | 0.966% / 3.13% | 0.982% / 4.60% |
| anc_speaker_65536 | 0.947% / 3.37% | 1.396% / 6.41% |
| anc_speaker_131072 | 0.970% / 2.91% | 2.452% / 10.21% |
| quiet_after | 0.973% / 3.21% | 0.871% / 3.88% |

`results.json` retains full-capture peaks, DC levels, settled metrics and volume
checks. `analysis.json` adds tone/band contrasts to quiet; these are total-level
contrasts, not isolated signal-to-noise ratios. `calibration_spectra.png` shows
both microphone spectra. WAV channel order is left=reference, right=error.

## DMA recovery and reproduction

Two initial recording attempts failed at frame 0; no host test audio had played.
Their logs are retained under `initial_dma_failure/` and `retry_dma_failure/`.
Reloading the same drain image restored recording, confirmed by a successful
513-frame check (`recovery.log`). The complete subsequent measurement sequence
passed. The image was not switched to REF1 or FXE3.

`calibrate.py` performs the bounded acquisition, records raw microphone data,
monitors host master volume, uses `guard_capture.py` for the ANC speaker probes,
and mutes the DAC in cleanup. `analyze.py` reproduces metrics and the plot.
Use system Python with SDK OpenSSL/LD_LIBRARY_PATH overrides cleared. Existing
results are protected against overwrite. No commit was requested or created.
