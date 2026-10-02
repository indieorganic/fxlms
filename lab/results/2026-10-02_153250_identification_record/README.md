# Identification recording and MATLAB estimation

## Main finding

The dominant error-microphone response arrives approximately **72.1 ms after
the electrical-reference ADC signal**. The current hardware path model has
750 taps at 24 kHz: only **31.25 ms**. The recorded response lies outside that
window. A delayed FIR explains 85–86% of held-out error-microphone signal
power, whereas an undelayed FIR limited to the hardware window explains
essentially none.

This is strong recorded-data evidence of a path-delay/model-window mismatch.
The data do not identify which speaker, amplifier, DSP, routing, or other
component introduces the delay. No FPGA timing defect is established here.

## Capture and implementation

Added `identify-record` to `kr260_dma/sw/kr260_anc_tool.c`, sharing the existing
REC2 live-capture transport. It records both raw ADC channels during hardware
identification and saves the final 750-tap hardware shat. No bitstream change
was needed. The new tool was compiled on the aarch64 board in this experiment's
separate directory; the usual `rec2_test/kr260_anc_tool` was not overwritten.

Wiring: left ADC is the user's line-level DAC reference; right ADC is err_mic.
Left must not be treated as ref_mic in these files. Host audio was muted for
capture and restored afterward. Settings: positive output gain 7549747
(approximately 0.9), both input gains 0.5, 3 seconds muted + 20 seconds
identification + 3 seconds muted. Three independent runs were captured.

Each run completed 480010 identification updates and captured exactly 624000
stereo frames at 24 kHz, with DAC peak 943719 Q1.23, zero live faults, zero
recording overflow, and zero clipped samples in either raw channel.

REC2's hardware marker indicates ANC, not identification. The metadata
therefore records ID counts/gains rather than claiming a sample-accurate
digital-probe launch time. The two ADC channels themselves are synchronized.

## MATLAB estimation and validation

`analyze_identification_record.m` fits causal FIRs with 128, 256, and 750 taps
and three ridge strengths. It uses 4–12 s for training, 12–17 s for model
selection, and 17–22 s for held-out testing. No model explains appreciable
held-out signal within the hardware's path window. The initial spectral
estimator uses 100 ms blocks; its very low unaligned coherence must not be
interpreted as proof of an unrelated microphone signal in the presence of
the subsequently discovered 72 ms delay.

`investigate_identification_delay.m` searches cross-correlation over ±1 s
using training data only, then fits a 750-tap FIR beginning 64 samples before
the strongest response lobe. The delay and FIR remain fixed on held-out data.

| Run | Strongest response lobe | Delay-aware test explained power | Test correlation |
|---|---:|---:|---:|
| 1 | 1730 samples / 72.083 ms | 85.73% | 0.9257 |
| 2 | 1733 samples / 72.208 ms | 84.99% | 0.9215 |
| 3 | 1733 samples / 72.208 ms | 84.86% | 0.9209 |

Independent one-second block checks consistently find the adjacent lobes at
1730 or 1733 samples. Their differing signs identify neighboring response
lobes, not a demonstrated polarity change or 3-sample timing jump. The peak
delay is not an exact estimate of first physical arrival.

The fitted models have 1666 or 1669 leading delay samples plus 750 FIR taps,
covering approximately 69–101 ms. They are stored as MAT files and CSVs with
explicit sample-lag columns under `matlab_identification/`. These are
electrical-reference-ADC-to-error-ADC models, not directly loadable internal
digital-probe-to-scaled-error shat files. Their gain and phase at 300/440 Hz
do not exactly reproduce the earlier pure-tone test: finite tail length,
different excitation, background noise, and model approximation remain.

## Consequences for ANC

The current hardware cannot represent the dominant measured response with
its 750-tap path model. Longer identification or a smaller adaptation step
cannot supply the missing delay taps. Repeated hardware shat estimates are
therefore not promoted as a corrected model.

The preferred setup correction is to identify and remove the excessive
signal-chain latency, using an amplifier/speaker path whose measured delay
and useful impulse-response tail fit the current model. If this latency must
remain, an explicit delay plus FIR is a possible architectural change, but
the same delay must enter filtered-reference generation and the complete
design must meet timing. Simply increasing PATH_LEN is not a drop-in fix.
Broadband feedforward ANC also needs sufficient reference lead time; a longer
secondary-path model alone does not provide that physical preview.

Restore the normal reference microphone before subsequent acoustic ANC tests.
No live acoustic cancellation test was performed with this electrical
reference substituted for the reference mic.

## Verification and reproduction

- Clean x86 compile with `gcc -O2 -Wall -Wextra ... -lm -lpthread`.
- Clean on-board aarch64 compile and selftest.
- Three successful identify-record captures with frame/count/fault checks.
- Existing live-record branch passed a 1-second run with zero output gain,
  preserving its ANC frame-marker validation; `live_regression.log`.
- Exact WAV frame counts and clipping checks: `wav_validation.json`.
- MATLAB baseline fits and independent delay-aware held-out prediction.

```matlab
addpath('/data/github/fxlms/matlab');
p='/data/github/fxlms/lab/results/2026-10-02_153250_identification_record';
analyze_identification_record(p);
investigate_identification_delay(p);
```

Board command (run through the documented sudo password handling when remote):

```bash
./kr260_anc_tool identify-record -t 20 -o id_1 -g 7549747 \
  --ref-gain 0.5 --err-gain 0.5 -r /dev/uio6 -u /dev/uio5
```

Capture script: `run_probe.py`; configuration: `metadata.json`; board logs:
`session.log` and `id_N.log`; recordings/coefficient files: `id_N_left.wav`,
`id_N_right.wav`, `id_N_shat.hex`, `id_N_markers.txt`. The archived script
inherits an unused `probe_peak` metadata key from the preceding tone-probe
script; `metadata.json` here has been corrected to document the actual ID
settings. MATLAB outputs are in `matlab_identification/`, especially
`delay_report.json`, `delayed_run_N.mat`, `delayed_run_N_fir.csv`, and
`delay_N.png`.
