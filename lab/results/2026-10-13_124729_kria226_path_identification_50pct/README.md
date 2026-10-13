# Rejected 50% path-identification probe

Board `192.168.2.226` ran `identify-record` for 20 seconds at output gain
4194304 (0.5), with reference and error input gains 0.5. Transport completed:
480007 identification iterations, nonzero DAC probe, zero live faults,
record overflow, and capture drops. Both raw ADC recordings clipped during
the probe: 700 left samples and 676 right samples. **Do not use** this run's
`id_1_shat.hex` for ANC. See `quality.json` and `id_1.log`.

The valid lower-gain retry is in the sibling
`2026-10-13_125044_kria226_path_identification_25pct` directory.
