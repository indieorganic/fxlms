# 440 Hz ANC trial after microphone adjustment — 2026-10-02

Fresh 30-second identification passed with nonzero DAC probe and no live faults. Played host 440 Hz at 6% PCM peak and captured 3 seconds ANC off, 12 seconds on, then 3 seconds off. Both input gains were 0.5; ID output +0.25, ANC output -0.25. Both raw WAVs were retrieved. Playback stopped and board audio disabled at completion.

Transport passed: 432000 frames, continuous ANC marker interval 72004..360008, no live faults, no record overflow. Neither microphone clipped.

Relative to the initial one-second baseline window, late ANC error tone decreased 4.25 dB and RMS decreased 4.12 dB. However, the error tone after ANC was disabled remained 4.12 dB below the initial baseline. Late ANC is only 0.13 dB below the final off baseline. Reference tone also changed (-1.23 dB during late ANC relative to initial baseline).

**Acoustic result is inconclusive.** The apparent reduction cannot be attributed to ANC because the off baselines do not agree and the level does not recover on disabling ANC. No cause for this drift is established. Hold positions and gains fixed and repeat off/on/off trials before claiming cancellation performance. Exact comparison windows are in summary.json.
