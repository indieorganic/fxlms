# Host synthetic noise and dual-microphone check — 2026-10-15

## Conclusion

The present levels do not clip and are usable for tone checks. **Do not increase
microphone gain or host volume merely to equalize peaks.** Keep the established
0.5/0.5 ANC input gains and 75% host volume for now. The more serious issue is a
strong background present before playback: this is not yet a clean test of
injected broadband-noise cancellation.

ANC remained off. Host playback is stopped, the FPGA output is disabled/gain
zero/muted, and the previous 0.5/0.5 input gains have been restored and read back.

## Procedure

Board 192.168.2.226, FXE3, registers `/dev/uio5`, DMA `/dev/uio4`.
Recorded both raw ADC channels simultaneously: 5 seconds quiet followed by two
10-second recordings during one continuous playback of the exact previous
`noise2.wav`. Source: 300/440/600 Hz tones plus 180–1000 Hz noise, stereo-identical
channels, 6.003% digital peak and 1.821% AC RMS. The default analog host output
was used, with stream volume unity and sink volume 75%, set after stream startup
and monitored throughout. No volume deviations or transport faults occurred.

Left is the established reference channel; right is error. Recordings are raw
24-bit ADC data, not input-gain-scaled controller samples. The original `record`
commands used their default unity stored input gains. This does not rescale the
raw recording, but changed the stored controller setting. `restore_gains.py`
restored 32768/32768 Q16 values (0.5/0.5); readback is in `restored_gains.txt`.
The repeat script now supplies those gains explicitly. `status_final.txt` is
from before restoration and therefore reports unity; retain both records.

## Levels across the two noise captures

| Metric | Reference | Error |
|---|---:|---:|
| Raw peak, % full scale | 37.92–41.71% | 25.16–25.26% |
| AC RMS, % full scale | 5.35–5.38% | 3.65–3.70% |
| Minimum digital headroom | 7.60 dB | 11.95 dB |
| Clipped samples | 0 | 0 |
| Quiet AC RMS, % full scale | 4.12% | 2.70% |
| Playback/quiet 180–1000 Hz level increase | 3.66–3.76 dB | 4.34–4.45 dB |
| Playback/quiet non-tone level increase | 0.82–0.85 dB | 0.65–0.73 dB |

The error channel is about 3.25–3.31 dB lower in overall RMS. This does not
require equalization: the microphones measure different acoustic paths, and
changing digital gain cannot improve ADC signal-to-background ratio. Input
gains of 0.5 halve these amplitudes at the controller boundary. They do not
increase ADC headroom. No conclusion about calibrated sound-pressure level is
possible from digital amplitudes alone.

Quiet peaks were already 37.95%/23.79% full scale. The noise has substantial
shared periodic structure, including prominent components around 240–330 Hz;
60 Hz exists but is not the dominant issue. These measurements cannot distinguish
ambient acoustic noise from power/electronic interference or another source.
Compared with the saved October 14 quiet check, quiet 180–1000 Hz RMS is 17.34 dB
higher at reference and 8.53 dB higher at error. This is a session difference,
not proof of a microphone fault; environmental/setup conditions may differ.

## Difference from source

After compensating recording start offset and estimated clock drift:

- Source-to-mic coherence at 300/440/600 Hz is approximately 0.87–0.97: the
  injected tones are clearly captured.
- Median source-to-mic coherence in the non-tone 180–1000 Hz band is only
  0.16–0.17 at reference and 0.107–0.108 at error. Background contamination
  limits interpretation of broadband transfer estimates.
- The recordings contain strong additional periodic/background components
  absent from the source WAV. Their spectra are not scaled copies of the WAV.
- The reference/error non-tone coherence is much higher (about 0.71 in the
  second run), indicating substantial common content. That common content is
  not necessarily the intended host stimulus.

Frequency-dependent microphone differences from cross-spectra (error relative
reference, two runs):

| Tone | Error/reference transfer magnitude | Error/reference phase |
|---|---:|---:|
| 300 Hz | −1.77 to −1.71 dB | −105.2 to −105.0° |
| 440 Hz | −5.60 to −5.53 dB | −177.9 to −177.7° |
| 600 Hz | −2.97 to −2.86 dB | +76.2 to +76.7° |

Phases are wrapped to ±180°. The frequency-dependent differences cannot be
corrected by a single gain setting. Coherence below unity also limits transfer
precision in the presence of the shared background.

Alignment uses notched broadband correlation, not just the periodic tones.
Independent source alignments suggest the error channel's source-related response
lags reference by approximately 1.31–1.33 ms. Treat this as a rough correlation
feature delay, not a calibrated acoustic flight time. Direct mic/mic correlation
instead peaks at one sample (0.042 ms), illustrating how common background can
mislead a simple delay estimate. Do not use that one-sample peak to judge ANC
preview. Absolute source/record offsets include independent playback/capture
start times; host and board do not share a trigger or clock. Estimated clock
slope is also uncertain because the broadband signal is weak relative to noise.

![Spectra, coherence, and waveforms](mic_analysis.png)

## Recommended next test

1. Keep the current output level and input gains.
2. Identify/reduce the playback-off background. Change one suspected source at
   a time and repeat a quiet recording; compare the periodic spectral components.
3. Repeat with broadband-only excitation once the background is lower. Check
   source/mic coherence and preview before attempting algorithm improvement.
4. If the background cannot be reduced, assess physical reference placement
   nearer the host speaker before increasing digital gains. Revalidate path
   identification after changing geometry or gains.

## Reproduction and files

`capture.py` operates the board and host speaker; it refuses to overwrite
`capture.json`. Use a new result directory for a repeat. `analyze.py` regenerates
metrics and the plot from saved WAVs without board access:

```bash
/usr/bin/python3 lab/results/2026-10-15_host_noise_mic_check/analyze.py
```

`analysis.json` contains detailed levels, transfer/coherence estimates, alignment
residuals and quiet/noise comparisons. `capture.json` retains source hash and
volume monitoring. Frequency-response gains use source-WAV and ADC full-scale
units and include the host volume, speaker, room and microphone response; they
are not calibrated physical gain measurements. `manifest.json` inventories the
saved evidence. Results have not been committed.
