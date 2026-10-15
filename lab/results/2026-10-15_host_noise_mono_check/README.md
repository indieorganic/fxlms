# Mono host-speaker setup check — 2026-10-15

Repeated the preceding setup test after the user changed the host speaker to
mono: 5 seconds quiet, followed by two 10-second raw dual-microphone captures
within one continuous noise playback. ANC remained off throughout.

## Conditions

- Board 192.168.2.226, existing FXE3 app, registers `/dev/uio5`, DMA `/dev/uio4`.
- Host analog sink at 75%, applied after playback startup and monitored; no
  deviations. Input gains explicitly held at 0.5/0.5. WAVs contain raw ADC data.
- A mono WAV was made by taking one channel from the previous stereo-identical
  source, without adding channels or increasing sample amplitude: 300/440/600 Hz
  tones plus 180–1000 Hz broadband noise, 6.003% digital peak.
- Mono stream mapping is handled by the host audio server. The physical speaker
  change is user-reported; the software cannot verify the number of transducers.
  The old source already had identical L/R samples, so converting the WAV alone
  does not establish a different acoustic configuration.
- No clipping, ADC/DAC/recording faults, or dropped frames were reported.
- Playback stopped; final audio enable/gain/mute readback was `[0, 0, 1]`.
  Final status confirms input gains remained 0.5/0.5.

## Levels

The RMS values below average the two captures; peaks are the maximum observed.
| Mic | Maximum peak | Mean playback RMS | Minimum headroom | Clipped samples | Non-tone source coherence |
|---|---:|---:|---:|---:|---:|
| Reference | 45.13% | 5.74% | 6.91 dB | 0 | 0.194 |
| Error | 27.20% | 3.33% | 11.31 dB | 0 | 0.129 |

## Comparison with previous setup

| Metric | Reference: previous → mono | Error: previous → mono |
|---|---:|---:|
| Mean playback RMS (% FS) | 5.37 → 5.74 | 3.68 → 3.33 |
| Maximum peak (% FS) | 41.71 → 45.13 | 25.26 → 27.20 |
| Median non-tone source coherence, averaged across runs | 0.163 → 0.194 | 0.107 → 0.129 |
| Quiet AC RMS change | −0.40 dB | −0.47 dB |
| Quiet 180–1000 Hz RMS change | −0.14 dB | −0.16 dB |

The background is essentially still present. The non-tone band rose only
1.30 dB at reference and 0.97 dB at error during playback compared with quiet.
The slight coherence improvement is not sufficient evidence of a clean
broadband benchmark. This is a sequential comparison, so ambient variation and
any placement change also affect the result.

300/440 Hz source-to-mic coherence remains approximately 0.93–0.97. At 600 Hz,
reference coherence is 0.82–0.84, but error coherence is only 0.33–0.42 versus
0.92 previously. The source-related error response at 600 Hz dropped from about
−2.7/−2.8 dB to −15/−16 dB (ADC/source digital scale). This suggests a changed
acoustic response; low coherence limits the precision, and these measurements
do not establish a specific cause such as a room null or speaker wiring.

Error/reference transfer, measured directly from simultaneously sampled mics:

| Tone | Magnitude, error relative reference | Wrapped phase |
|---|---:|---:|
| 300 Hz | −6.34 to −6.49 dB | −100.6 to −102.5° |
| 440 Hz | −6.02 to −6.19 dB | −179.0 to −179.5° |
| 600 Hz | −10.99 to −11.37 dB | +24.8 to +27.0° |

Error overall RMS is 4.73–4.74 dB below reference. A single gain change cannot
correct the frequency-dependent difference. Direct broadband mic correlation
again peaks at one sample (0.042 ms), likely influenced by common background;
independent source alignment gives a roughly 1.3 ms relative feature delay.
Neither establishes sufficient acoustic preview without stronger broadband
source coherence and independent secondary-path timing measurements.

## Recommendation

Keep 75% host volume and 0.5/0.5 input gains for now. Levels are unclipped, but
reference peak headroom is only 6.91 dB, so avoid blindly raising volume. The
mono change did not eliminate the background limitation. Investigate the
playback-off noise first, then repeat a broadband-only source check. Recheck
calibration after physical setup changes before interpreting ANC comparisons.

![Spectra, coherence and waveforms](mic_analysis.png)

## Files and reproduction

`capture.py` operates host playback and board capture and refuses to overwrite
an existing capture summary. Use a fresh result directory for another run.
`analyze.py` repeats the previous analysis on the mono source, correcting source
start offset and estimated clock drift. Source/ADC magnitude ratios include host
volume, speaker, room and microphone; they are not calibrated physical gains.
Low-coherence transfer bins and correlation delays remain uncertain.

```bash
OPENBLAS_NUM_THREADS=1 /usr/bin/python3 lab/results/2026-10-15_host_noise_mono_check/analyze.py
/usr/bin/python3 lab/results/2026-10-15_host_noise_mono_check/compare.py
```

`compare.py` uses the immediately preceding result directory
`../2026-10-15_host_noise_mic_check/`. `analysis.json`, `comparison.json`, raw
WAVs and status/volume logs retain the evidence. No results were committed.
