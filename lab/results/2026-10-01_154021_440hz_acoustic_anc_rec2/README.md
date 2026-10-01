# 440 Hz acoustic ANC trial

Board 192.168.1.138, REC2 image and tool. Host stimulus amplitude increased by 20% relative to the prior trial: 5% to 6% full scale, with host sink volume unchanged. Microphone digital gains 0.5, identification output +0.25, ANC output -0.25.

Fresh identification passed. Recorded 432000 frames at nominal 24 kHz: 3 seconds baseline, 12 seconds ANC, 3 seconds baseline. Capture passed the tool fault/clock/overflow/continuous-marker checks; WAVs retrieved to host. Playback stopped and board audio disabled after testing.

Comparing one-second baseline and late ANC windows, the error microphone's 440 Hz component fell 2.66 dB, but total RMS rose 0.17 dB. Reference tone rose 0.21 dB; post-ANC error tone differed from initial baseline by -0.39 dB. This is a single-trial observation, not evidence of overall noise reduction. Six error-channel samples clipped, so the trial does not pass the no-clipping acoustic acceptance criterion. See summary.json for window bounds and clipping locations.
