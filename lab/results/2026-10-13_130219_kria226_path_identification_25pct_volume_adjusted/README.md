# Path identification after speaker-volume adjustment

Board: `kria`, `192.168.2.226`, `kr260_axil_dma_drain`. The operator adjusted
the physical speaker volume after the preceding 25% probe clipped. This run
kept the **FPGA output gain unchanged** at 2097152 Q1.23 (0.25) and kept
both input gains at 0.5. The host speaker was muted during identification;
its prior mute state was restored afterward.

The board recorded a 3-second baseline, 20 seconds of identification, and a
3-second trailing baseline: 624000 raw frames per microphone at 24 kHz,
24-bit. `ID_RECORD_PASS` reported 480007 iterations and a nonzero DAC peak
of 262144 Q1.23. The capture had zero live faults, record overflow, capture
drops, and clipped samples. The raw ADC peaks during identification were
0.6660 FS on left/ref and 0.6655 FS on right/error. `id_1_shat.hex` has
750 nonzero taps, no saturated taps, and a maximum absolute coefficient of
0.4167 FS.

Compared with the earlier unclipped 25% identification
(`../2026-10-13_125044_kria226_path_identification_25pct`), the SHAT tap
vectors have correlation 0.9527, norm ratio 0.9542 (new/old), and relative
difference norm 0.3040. These numbers show broad similarity, not bit-exact
repeatability. The immediately preceding 25% repeat clipped 151 samples on
each mic and its SHAT should be rejected; this volume-adjusted run passed
the unclipped capture check.

`quality.json` summarizes the microphone levels and transport checks.
`id_1_left.wav`, `id_1_right.wav`, `id_1_shat.hex`, `id_1_markers.txt`,
`run_probe.py`, and the logs provide the capture and reproduction record.
No offline acoustic-path fit or ANC attenuation test was performed in this
run. The two microphone channels had nearly identical waveforms in the
preceding host-tone test, so their wiring and placement still need checking
before interpreting this as an independently validated acoustic path.
