# Replacement error-microphone setup check — 2026-10-15

## Conclusion

The replacement did **not** improve the error channel's ability to capture the
host noise in this setup. The channel is unclipped, but source-related response
is weaker while the playback-off background remains. Do not compensate by
raising digital mic gain: that would amplify the background as well.

This is a sequential setup comparison, not proof of a defective replacement
microphone. Placement, orientation, sensitivity, connections and ambient changes
remain possible contributors.

## Conditions

Same test as the preceding mono-speaker run: 5 seconds quiet and two 10-second
raw simultaneous microphone captures during continuous source playback. Source
is the same mono 300/440/600 Hz plus 180–1000 Hz noise, unchanged amplitude.
Host volume 75%, explicitly applied after playback starts and monitored.
KR260 at 192.168.2.226, existing FXE3 app, input gains 0.5/0.5, ANC off.
Left is reference; right is the user-replaced error microphone.

No clipped samples, recording faults, frame drops or volume deviations occurred.
Playback has stopped. Final board controls are audio disabled, gain zero, mute
asserted; final status verifies input gains remain 0.5/0.5. No FPGA changes.

## Levels

RMS values average the two noise captures; peaks are the maximum observed.
| Mic | Maximum peak | Mean playback RMS | Minimum headroom | Clipped samples | Non-tone source coherence |
|---|---:|---:|---:|---:|---:|
| Reference | 41.93% | 5.91% | 7.55 dB | 0 | 0.194 |
| Error | 27.20% | 2.92% | 11.31 dB | 0 | 0.041 |

## Previous error mic versus replacement

| Metric | Previous mono setup | Replacement error mic |
|---|---:|---:|
| Error playback AC RMS | 3.33% FS | 2.92% FS |
| Error quiet AC RMS | 2.56% FS | 2.77% FS |
| Error peak during playback | 27.20% FS | 27.20% FS |
| Error non-tone playback/quiet increase | 0.97 dB | 0.13 dB |
| Error non-tone source coherence | 0.128 | 0.041 |
| Reference non-tone source coherence | 0.194 | 0.194 |

The error channel's quiet total RMS rose 0.70 dB, and quiet 180–1000 Hz RMS rose
0.81 dB. The reference quiet RMS changed by only +0.28 dB. Shared periodic
background remains, with prominent components near 240/255/270/301/316 Hz.

The replacement error channel's source-to-mic coherence is about 0.76 at 300 Hz,
0.81–0.84 at 440 Hz, and 0.37–0.39 at 600 Hz. The source-related 300/440 Hz
transfer magnitude is approximately 6 dB below the previous error microphone's
response. The 600 Hz response remains weak. These estimates include speaker,
room, microphone and conversion effects; they are not calibrated sensitivity
measurements or SPL readings.

The reference response was not perfectly unchanged: its 600 Hz source-related
response also decreased, while 300 Hz increased slightly. Therefore the setup
cannot isolate microphone hardware from all acoustic changes.

Error/reference direct cross-spectral transfer:

| Tone | Error/reference magnitude | Wrapped phase |
|---|---:|---:|
| 300 Hz | −13.03 to −13.51 dB | −96.2 to −98.0° |
| 440 Hz | −12.03 to −13.04 dB | −170.9 to −176.6° |
| 600 Hz | −7.26 to −7.29 dB | +21.0 to +21.5° |

Error total RMS is 6.07–6.17 dB below reference. Equalizing those RMS values
would not repair the weak source/background ratio.

## Alignment correction and limitations

The first analysis tried independently aligning both microphones against the
source. Weak error-mic broadband signal caused a false match in the first
capture, producing implausible transfer values. That rejected analysis is kept
as `initial_independent_alignment.json` for diagnosis; **do not use it as the
final result**.

The final analysis uses the reference channel's estimated source offset and
clock slope for **both** microphones, which share the same ADC clock. This
preserves relative acoustic phase/delay in the error transfer rather than
allowing it to select an unrelated source segment. `compare.py` recomputes the
previous error-mic coherence with this same shared timing method. It does not
modify the previous evidence directory.

Source transfer phases use the chosen reference-alignment origin; only the
simultaneous mic/mic phases above are directly comparable across independent
recordings. Low coherence limits transfer estimates. Correlation peaks dominated
by common background do not establish useful ANC acoustic preview.

![Replacement microphone spectra and coherence](mic_analysis.png)

## Recommendation

Keep 75% volume and 0.5/0.5 gains for controlled follow-up checks. Verify the
replacement microphone's orientation, placement and connection, then investigate
the common playback-off noise. A controlled microphone/channel swap with fixed
positions can help distinguish microphone behavior from channel/wiring behavior.
Do not reuse old path identification uncritically after a microphone change.
The current error channel is not ready for a clean injected broadband ANC
benchmark.

## Reproduction

`capture.py` operates host playback and the board and refuses to overwrite an
existing capture. Use a fresh result directory for another test. Offline:

```bash
OPENBLAS_NUM_THREADS=1 /usr/bin/python3 lab/results/2026-10-15_err_mic_replacement_check/analyze.py
OPENBLAS_NUM_THREADS=1 /usr/bin/python3 lab/results/2026-10-15_err_mic_replacement_check/compare.py
```

`compare.py` reads `../2026-10-15_host_noise_mono_check/`. Raw WAVs, volume/status
logs, final metrics, plots and hashes are retained. Results are not committed.
