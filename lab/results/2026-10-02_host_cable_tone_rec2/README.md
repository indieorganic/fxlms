# Host-only REC2 rerun: invalid capture

Board: `192.168.2.224`, `kr260_axil_dma_rec2`, matching tool at
`~/kr260_axil_dma/rec2_deploy_20261002/kr260_anc_tool`.

The 300 Hz host electrical-loop script passed `status`, `selftest`, and
30-second identification. Identification advanced about 720,000 samples,
reported nonzero DAC probe peaks, and reported `live_faults=0x0`.
The 12-second `live-record` stage failed with `live_faults=0x4` while
`audio_status=0x1` indicated clock lock. The tool wrote no capture WAVs.
This attempt has no valid ANC measurement. See `identify.log` and
`live-record.log` for the board output.
