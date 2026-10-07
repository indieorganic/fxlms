# Repeat 500 Hz ANC test on 192.168.1.138

Repeated the preceding trial with the same REC2 image, saved SHAT from
`../2026-10-05_144017_kria138_500hz_anc_preparation/`, host 500 Hz tone at
6% PCM peak and 100% sink/stream volume, -0.5 ANC output gain and 0.5 input gains.
Capture: 3 seconds off, 12 seconds on, 3 seconds off; 432000 stereo frames
at 24 kHz. Raw channels are saved as ref_mic.wav (left) and err_mic.wav (right).

The run completed without live faults, recording overflow, capture drops, or
ADC clipping. The previous intermittent 0x4 fault did not recur in this run;
this does not establish that the underlying fault is fixed.

Error-channel 500 Hz amplitude: 0.00532806 before, 0.00532764 late ANC-on,
0.00536012 after (full-scale units). Reduction is **0.0007 dB**, effectively
zero. Post/pre baseline tone difference is only 0.052 dB.

Total RMS fell by 8.07 dB from the early baseline to late ANC-on, but remained
low after ANC was disabled. It must not be interpreted as 500 Hz cancellation.
Additional window means and mean-removed RMS are in dc_check.json.

Playback finished and the board command muted/disabled output. Exact markers,
window metrics, coefficients and logs are preserved. No firmware/source changes.
