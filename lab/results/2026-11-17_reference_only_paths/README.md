# Fresh acoustic paths for the reference only FIR improvement experiment

Seven synchronized probe captures were completed with the retained FXD2 image.
Each used a 24-second probe interval and three seconds of baseline on each side.
Output gain was 131072 Q23, except the half-level secondary probe at 65536;
limiter was 65536 and microphone input gains were 0.5/0.5. Analysis uses the
actual recorded DAC command and raw microphone units, preserving sample origin.

`analyze_paths.py` fits 1024-tap FIRs from seconds 5–25. It averages the first two
reference-path fits and validates against separate third/fourth captures.
`averaging_report.json` and `measured_paths.mat` contain the results.

The secondary path is repeatable, with a 24-sample impulse peak and 1.98% FIR
norm difference. The averaged reference path fails the declared model-confidence
gates: held-out R² is about 0.002, and band prediction gain is below 0.05 dB.
This is not an adequate basis for promoting more aggressive controller gains.

`deploy_board.py` loads the separately retained diagnostic app and checks its
version, hash, aarch64 tool build and DDR operation. `measure.py` acquires the
probe records and mutes output in cleanup. `restore_drain.py` restores the
original app and verifies recording. `finish.py` verifies the drain app is active
and restores reference/error gains 1.0/0.5 with output gain zero and mute enabled.
See `restored_controls.json` and `final_status.log` for final state.
