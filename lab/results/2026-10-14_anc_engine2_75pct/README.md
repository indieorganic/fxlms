# FXE2 bounded acoustic acceptance at verified 75% host volume

The preceding FXE2 trials found the host master at raw 62/65536 (displayed 0%).
This repeat restores the user's previously requested **75%**, verifies it during
each playback, and preserves the original failed-stimulus recordings separately.

Board: 192.168.2.226, app `kr260_axil_dma_engine2`, bitstream SHA-256
`7fa9cb52bebb7cd50a44423271d001799deb0cd2ffc4fd75ca52fb3d15f52711`.
On-board tool: `/home/ubuntu/kr260_axil_dma/engine2_test/kr260_anc_tool`.

Fresh identification used DAC +0.03125, error/reference input gains 0.5.
Live tests used DAC +0.015625, the same mic gains, mu 24576, effective SHAT
scale 0.5, limiter 65536 Q23 and external peak guard 58982 Q23. Physical
speaker controls were not changed. Each host tone was 6% PCM peak, with the
stream open across its complete 3 s off / 12 s ANC / 3 s off capture.

| Tone | Error-tone reduction | Total error RMS reduction | Tone recovery after ANC |
|---|---:|---:|---:|
| 200 Hz | 32.32 dB | 11.29 dB | −0.012 dB vs initial baseline |
| 500 Hz | 25.29 dB | 1.98 dB | −0.034 dB vs initial baseline |

Both runs had zero clipping, saturation, weight clamps, guard trips, live
faults, capture drops and DDR overflow. Exact C replay of recorded inputs
matches all original final telemetry, sample/update counts, maximum update
and peak weight norm. Hardware per-frame controller output is not captured.

These two single-tone cases demonstrate useful cancellation. They do not
establish broadband stability or performance after moving microphones/speakers.

## Evidence and reproduction

- `summary.json`: full settings, host volume during/after playback, raw metrics.
- `analysis.json`: before/ANC-tail/after two-second windows and off recovery.
- `acoustic_result.png`: raw error RMS and before/ANC spectra.
- `*_markers.txt`: core and physical-guard diagnostics plus gain/SHAT provenance.
- `*_guard.json`: independent board-side DAC peak/duration guard.
- `*_left.wav` / `*_right.wav`: raw reference/error captures, including fresh ID.
- `hardware_replay.json`: independent configured-C comparison.

Reanalyze without hardware:

```bash
/usr/bin/python3 lab/results/2026-10-14_anc_engine2_75pct/analyze_results.py
/usr/bin/python3 lab/results/2026-10-14_anc_engine2_75pct/replay_board.py
/usr/bin/python3 lab/results/2026-10-14_anc_engine2_75pct/plot_results.py
```

For another physical run, copy `run_acoustic.py` and `guard_capture.py` into a
new sibling results directory and run the copied script with board and host
audio access. It explicitly sets host master to `75%` (include the percent
sign), runs fresh identification, and stops on a guard/clipping failure. It
refuses to overwrite an existing summary. The board and host playback are
stopped on exit. Physical speaker controls and FPGA gains are unchanged.

Final state: board audio disabled, output gain zero, output muted; host playback
stopped, host master 75%. See [the design report](../../../docs/anc_engine_fxe2.md)
for interfaces, build steps and remaining limitations.
