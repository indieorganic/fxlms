# 440 Hz ANC test at 50% output — 2026-10-02

Increased live output magnitude from 0.25 to 0.5, retaining reversed polarity (-4194304 Q1.23). Fresh identification used +0.5, and both digital microphone gains remained 0.5. Host tone remained 440 Hz at 6% PCM amplitude. Amplifier hardware knobs were not changed by software.

Identification completed with nonzero DAC probe and zero live faults. Captured 3 seconds off, 12 seconds ANC on, and 3 seconds off (432000 frames), with continuous ANC markers 72003..360007. No recording overflow, ANC faults, or raw microphone clipping. Both WAVs retrieved; playback stopped and board audio disabled after testing.

Compared with initial baseline, late ANC increased the error tone by 2.81 dB and total RMS by 0.42 dB. Final ANC-off tone was also 2.61 dB above initial baseline. Thus late ANC was 0.19 dB louder than the final off baseline. Reference tone changed +0.84 dB during late ANC.

No cancellation improvement is demonstrated. The off baselines disagree, so the increase cannot confidently be assigned to ANC. Raising output gain did not yield a convincing off/on/off improvement in this trial. Exact amplitudes, clipping checks and window bounds are saved in summary.json. Subsequent tests should control source/path drift and revalidate secondary-path identification before further gain increases.
