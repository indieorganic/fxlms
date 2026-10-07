# MATLAB-style synthetic noise ANC — kria139, 2026-10-07

## Stimulus and setup

The host speaker played the Phase-B reference mixture from
`matlab/gen_fxlms_online_path_id_bittrue_fs_fixed_v2.m`:

```
0.18*sin(2*pi*60*t) + 0.14*sin(2*pi*120*t+0.2)
+ 0.12*sin(2*pi*180*t+0.4) + 0.08*sin(2*pi*240*t+0.6)
+ 0.05*randn(...)
```

MATLAB generated a continuous 45-second 24 kHz stereo file with rng(7),
skipping the 48000 Phase-A probe draws to match the model RNG prefix.
The model's +/-0.95 clipping was retained. The entire signal was uniformly
scaled to 6% PCM peak (RMS 0.0186 FS) and given 50 ms endpoint fades.
This uses the same mixture, not the exact unscaled two-second model run;
the host speaker/acoustic path replaces the simulated primary FIR.
Generation code, seed, exact scale and WAV are saved here.

Board: kria139, 192.168.1.139, corrected `kr260_axil_dma_drain` image.
ANC output -50%, ref/error digital gains 0.5. Reused the immediately preceding
unclipped 50% hardware path identification:
`../2026-10-07_142105_kria139_440hz_anc_50pct_preparation/`.
Host sink and unity stream settings saved in host_sink.txt/run_trial.py.
Capture: 3 seconds off / 24 seconds on / 3 seconds off, 720000 stereo frames,
24 kHz/24-bit, raw ref_mic.wav (left) and err_mic.wav (right).

## Results

MATLAB analyzed equal two-second windows using exact ANC frame markers:
initial baseline 0.5001–2.5001 s and late ANC 24.5003–26.5003 s.
Final baseline 27.5003–29.5003 s checks whether the source returned.

- Error-mic AC RMS reduction: **10.95 dB** (mean removed).
- Total RMS reduction: 11.22 dB; some DC drift is present.
- Error tone-band reductions (Hann PSD integrated within +/-5 Hz):

| Frequency | Reduction |
|---|---:|
| 60 Hz | 0.51 dB |
| 120 Hz | 0.12 dB |
| 180 Hz | -0.20 dB |
| 240 Hz | 26.06 dB |

- Coherent 240 Hz component reduction: 27.22 dB.
- Non-tone power, 20 Hz–12 kHz excluding those tone bands: **increased 1.09 dB**.
- Final baseline error AC RMS was 0.99 dB above the initial baseline.
- Reference AC RMS changed +0.96 dB during ANC.
- No clipping on either channel; peaks ref=0.05413 FS, err=0.10518 FS.
- Zero live faults, recording overflow or dropped captures; clock locked.

The large overall improvement is dominated by cancellation of the strong
240 Hz component at the error microphone. This single trial does not show
broadband Gaussian-noise cancellation or equivalence to MATLAB's simulated
plant/attenuation. The actual speaker/room/microphone frequency response is
strongly uneven. Small per-band changes should be interpreted alongside the
~1 dB baseline/reference variation.

See analysis.json for complete window metrics and analysis.png for RMS over
time and before/on/after spectra. Playback finished; ANC output muted/disabled.

Reproduce analysis with:

```matlab
run('lab/results/2026-10-07_142646_matlab_noise_kria139_anc_50pct/analyze_noise.m')
```
