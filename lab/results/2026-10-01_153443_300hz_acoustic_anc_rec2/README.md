# REC2 acoustic ANC retry — 2026-10-01

Board: 192.168.1.138, REC2 tool and image. Host analog default sink played a 300 Hz, 5% full-scale tone at unchanged sink volume. Both input gains were 0.5; identification output gain +0.25, ANC output gain -0.25, preserving the previous reversed-sign experiment.

Fresh 30-second secondary-path identification passed with 720012 completed samples, nonzero DAC probe and zero live faults. Requested live capture: 3 seconds baseline, 12 seconds ANC, 3 seconds baseline.

The ANC capture failed with `live_faults=0x4`, `audio_status=0x1` (clock locked). Record overflow was zero. The tool rejected the run and did not write WAVs; no acoustic attenuation can be reported. Cleanup stopped host playback and disabled board audio. Status after cleanup clears the live fault and must not be used to label this trial a pass.

See `trial.log`, `failure.json`, `shat.hex`, and `host_sink.txt`. `run_trial.py` is the exact script used.
