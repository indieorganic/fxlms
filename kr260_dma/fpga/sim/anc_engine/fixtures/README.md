# Measured low-level regression input

`200hz_q15.txt`: 24,000 signed reference/error pairs, 24 kHz. Extracted from
`lab/results/2026-10-14_three_core_tone_sweep_75pct/200hz_engine_{left,right}.wav`
at that run's `anc_first_frame`. Raw signed Q23 PCM is scaled by 0.5 then
truncated to Q15 (equivalently arithmetic shift right 9).

`shat_q15.txt`: the same sweep's `fresh_id_shat.hex`, sign-extended Q23 then
arithmetic shift right 8. Retains the original unscaled path to reproduce
the deployed dead zone. Q24 activity in this prerecorded-error replay is
not a closed-loop attenuation measurement.

Run `python3 kr260_dma/fpga/sim/anc_engine/run_recorded.py` from the repository.
