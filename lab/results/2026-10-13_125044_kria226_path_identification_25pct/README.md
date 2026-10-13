# KR260 secondary-path identification at 25% output gain

Board: `kria`, `192.168.2.226`, `kr260_axil_dma_drain` image. The host
speaker was muted for this run and its previous mute state restored. The
board's output probe used Q1.23 gain 2097152 (0.25); reference and error
input gains were each 0.5. The 20-second identification had 3-second raw ADC
captures before and after it, for 624000 frames per channel at 24 kHz,
24-bit. Left is `ref_mic`; right is `err_mic`.

`ID_RECORD_PASS` reported 480008 iterations, DAC peak 262144 Q1.23, zero
live faults, and zero record overflow. Post-run status showed zero capture
drops and a locked audio clock. The raw ADC channels did not clip:

| Channel | Peak during identification (FS) | RMS during identification (FS) | Clipped samples |
|---|---:|---:|---:|
| Left / reference | 0.7255 | 0.1396 | 0 |
| Right / error | 0.7256 | 0.1395 | 0 |

`id_1_shat.hex` has 750 nonzero taps and no saturated taps. Its maximum
absolute coefficient is 0.4578 FS. This is an unclipped, transport-clean
hardware estimate for this configuration. No offline plant-fit or ANC
attenuation test was performed, and the two mic channels were nearly identical
in the preceding 440 Hz host-speaker recording; check physical wiring and
placement before treating the estimate as an acoustic path validation.

Use output gain 0.25 and the same 0.5 input gains in any subsequent ANC
trial. `quality.json` summarizes the recordings; `run_probe.py` and the logs
show the procedure. The earlier 50% probe clipped and was rejected.
