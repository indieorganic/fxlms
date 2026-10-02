# 440 Hz ANC test at 90% output — 2026-10-02

Raised digital live output gain magnitude to 0.9 (-7549747 Q1.23, reversed polarity). Fresh 30-second identification used +0.9; both microphone digital gains remained 0.5. Host tone stayed 440 Hz at 6% PCM peak. Physical amplifier knobs were not changed by software.

Identification completed with nonzero DAC probe and zero faults. Captured 3 seconds off, 12 seconds ANC, and 3 seconds off: 432000 frames, continuous ANC markers 72003..360009. Capture completed without ANC faults or recording overflow. Both WAVs retrieved; playback stopped and board audio disabled afterward.

Late error-mic tone was 2.33 dB below the initial off baseline and total RMS was 3.10 dB lower. However, final off tone was also 1.59 dB below the initial baseline; late ANC was only 0.74 dB below final off. Reference tone changed -0.13 dB during late ANC. This suggests a possible modest benefit, but baseline drift means this single run does not establish 2.33 dB attributable ANC attenuation. Repeat with stable geometry/source and compare both off baselines before drawing a performance conclusion.

Exact amplitudes, clipping counts and window bounds are in summary.json. WAVs: ref_mic.wav and err_mic.wav. No microphone clipping was detected.
