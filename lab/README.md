# KR260 laboratory files

The current REC2 FPGA architecture, RTL interfaces, and software commands
are documented in [`docs/kr260_rec2_design_report.md`](../docs/kr260_rec2_design_report.md).

- `guides/` contains the remote operation runbook and physical lab guide. See [proposed acoustic setup adjustments](guides/LAB_GUIDE.md#9-proposed-acoustic-setup-adjustments-2026-10-01) for placement, analog gain staging, identification checks, and instrumentation recommendations from the 440 Hz investigation.
- `guides/ONE_BOARD_LIVE_CAPTURE_TEST_PLAN.md` covers simultaneous live ANC and 30-second stereo capture on one KR260.
- `guides/HOST_AUDIO_CLOSED_LOOP_TEST_PLAN.md` covers a cable-only KR260/host test with a MATLAB-emulated error microphone and secondary path.
- `scripts/board_scripts/` contains scripts deployed with the KR260 board bundle.
- `scripts/host_scripts/` contains host-side capture orchestration. See `scripts/host_scripts/REPEAT_CABLE_TONE_ANC.md` for the measured 300 Hz cable ANC repeat procedure.
- `results/` contains board WAVs, coefficients, markers, and test reports.
- `wav/` contains calibration audio. Regenerate the four channel WAVs with `matlab/gen_calibration_wav.m`.

FPGA design sources remain under `kr260_dma/fpga/`; the board CLI source remains under `kr260_dma/sw/`.
