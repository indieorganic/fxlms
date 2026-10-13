# ANC noise test on kria (.138), 2026-10-13

Used the latest path identification (`2026-10-13_151742_kria138_path_identification_50pct`), drain FPGA image, reversed 50% ANC output (-4194304 Q1.23), and 0.5 reference/error input gains. Host stimulus is the existing 45-second 300/440/600 Hz plus 180–1000 Hz Gaussian noise waveform at 6% PCM peak, with existing sink volume (saved in `host_sink.txt`). The 30-second capture comprises 3 seconds off, 24 seconds on, and 3 seconds off. Playback and ANC ended after the test.

## Results

MATLAB analysis of equal 2-second windows, excluding transitions, found essentially no overall reduction: **0.103 dB** error-mic AC RMS reduction. The 300 Hz band increased **2.859 dB**, while 440 Hz decreased **3.289 dB** and 600 Hz decreased **0.968 dB**. Non-tone power decreased 0.141 dB. Positive reduction denotes quieter ANC-on output; tone bands are ±5 Hz.

Error-mic post/pre baseline difference was +0.013 dB. Reference late-on/off RMS change was -0.049 dB. One trial does not establish repeatability or diagnose the cause of the limited cancellation.

All 720000 frames were retrieved. No microphone clipping, live faults, record overflow, or capture drops. Reference peak 14.22% FS; error peak 11.84% FS. Successful transport does not imply successful broadband cancellation.

Files: `ref_mic.wav`, `err_mic.wav`, `shat.hex`, `markers.txt`, `capture.json`, and `analysis.json`. `analysis.png` plots the time-varying levels and error spectrum. `run_trial.py` captures the experiment; `analyze_noise.m` reproduces measured-data analysis (not a predictive ANC simulation).
