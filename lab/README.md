# KR260 laboratory files

- `guides/` contains the remote operation runbook and physical lab guide.
- `guides/ONE_BOARD_LIVE_CAPTURE_TEST_PLAN.md` covers simultaneous live ANC and 30-second stereo capture on one KR260.
- `scripts/board_scripts/` contains scripts deployed with the KR260 board bundle.
- `scripts/host_scripts/` contains host-side capture orchestration.
- `wav/` contains calibration audio. Regenerate the four channel WAVs with `matlab/gen_calibration_wav.m`.

FPGA design sources remain under `kr260_dma/fpga/`; the board CLI source remains under `kr260_dma/sw/`.
