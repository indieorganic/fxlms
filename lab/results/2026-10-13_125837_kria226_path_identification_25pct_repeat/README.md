# Rejected 25% path-identification repeat

This repeat on `192.168.2.226` kept FPGA output gain 2097152 Q1.23 (0.25)
and both input gains at 0.5. The 20-second `identify-record` command passed
transport checks with 480007 iterations, a nonzero DAC probe, zero live
faults, zero record overflow, and zero capture drops. Both raw ADC channels
clipped 151 samples during identification. **Do not use** this run's SHAT
for ANC. The subsequent run after a physical speaker-volume adjustment is
in `../2026-10-13_130219_kria226_path_identification_25pct_volume_adjusted`.
