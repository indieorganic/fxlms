# 440 Hz ANC test at 75% output — 2026-10-02

Increased live output gain magnitude from 0.5 to 0.75, retaining reversed polarity (-6291456 Q1.23). Fresh identification used +0.75, and both digital microphone gains stayed 0.5. Host tone remained 440 Hz at 6% PCM peak. No physical amplifier knob adjustment was made.

Fresh 30-second identification passed with a nonzero probe and zero live faults. Recorded 3 s off, 12 s ANC on, and 3 s off, totaling 432000 samples per microphone. Continuous ANC markers: 72003..360007. No ANC faults or recording overflow. Playback stopped and board audio disabled after capture. Raw WAVs retrieved to host.

The late error-mic 440 Hz component increased 0.05 dB versus the initial off baseline, while total RMS increased 0.65 dB. The final off tone was 0.10 dB above the initial baseline; late ANC was just 0.05 dB below final off. Reference tone changed -0.12 dB during late ANC.

Unlike the preceding 25% and 50% trials, the off tone baselines are stable in these selected windows. This trial demonstrates no meaningful 440 Hz cancellation at the 75% output setting. Further output increase alone is not supported by these measurements. Exact metrics, clipping counts and windows are in summary.json; recordings are ref_mic.wav and err_mic.wav.
