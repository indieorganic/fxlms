from pathlib import Path
import json,hashlib
P=Path(__file__).resolve().parent
r=json.loads((P/'results.json').read_text());a=json.loads((P/'analysis.json').read_text());c=json.loads((P/'calibration_repeat.json').read_text())
s={ (x['pattern'],x['core']):x for x in a['summary']}
text='''# ANC3 real-noise comparison — 2026-11-17

Board: `192.168.2.226`, app `kr260_anc3`, version `0x414e4333`, build commit
`a7a662e`. See `deployment.json` for the image hash and tool/UIO mapping.
The four real recordings under `wave/` were used; the synthetic file was excluded.
Two repetitions rotate pattern and core order. Each pattern/repetition has its
own ANC-off baseline followed by all three cores. Each capture lasts 30 seconds:
3 seconds before ANC, 24 seconds ANC, 3 seconds after. Analysis uses seconds 5–26.

## Results

Positive dB denotes reduction; negative dB denotes growth. The main table is the
median of two **off-window-adjusted 180–1000 Hz estimates**, not a proof of
repeatable cancellation. The correction adds the ANC-off level difference
between each active trial and its paired baseline to their raw band-level
reduction. It compensates for a constant level shift, but cannot remove
nonstationary background changes within a run.

| Real-noise pattern | Reference-only | FxLMS | anc-engine |
|---|---:|---:|---:|
'''
for name in ['airplaneinterior','citynoise','citypark','factoryfan']:
 vals=[s[name,k]['off_adjusted_band_db'] for k in ['reference','fxlms','engine']]
 text+='| '+name+' | '+' | '.join('N/A' if x is None else f'{x:+.2f} dB' for x in vals)+' |\n'
text+='''
Raw paired 180–1000 Hz level differences, before the off-window correction:

| Real-noise pattern | Reference-only | FxLMS | anc-engine |
|---|---:|---:|---:|
'''
for name in ['airplaneinterior','citynoise','citypark','factoryfan']:
 vals=[s[name,k]['band180_1000_db'] for k in ['reference','fxlms','engine']]
 text+='| '+name+' | '+' | '.join('N/A' if x is None else f'{x:+.2f} dB' for x in vals)+' |\n'
text+='''
Repeat-level adjusted estimates:

| Pattern | Core | Repetition 1 | Repetition 2 |
|---|---|---:|---:|
'''
for name in ['airplaneinterior','citynoise','citypark','factoryfan']:
 for core in ['reference','fxlms','engine']:
  vals=s[name,core]['repeat_adjusted_band_db']
  text+='| '+name+' | '+core+' | '+' | '.join(f'{v:+.2f} dB' for v in vals)+(' | N/A' if len(vals)==1 else '')+' |\n'
valid=sum(v['valid'] for v in r['runs'].values());aligned=sum(x.get('alignment',{}).get('usable',False) for x in a['rows'])
text+=f'''
## Validity and limits

- Completed schedule: **{r['complete']}**; {valid}/{len(r['runs'])} captures valid.
- Disabled cores: `{r['disabled']}`. Invalid runs are retained and excluded.
- Exact waveform alignment passed the off-reference-window quality gate for
  **{aligned}/{len(a['rows'])}** active trials. Remaining comparisons use unaligned
  long-window levels. Weak reference correlation limits a causal interpretation.
- Several ANC-off error levels changed by multiple dB. Therefore large raw
  reductions cannot be attributed entirely to ANC. Examine the corrected
  estimates and their repetition spread; no precise winner is established
  when these differences are comparable to drift or trial variability.
- These short source recordings may repeat within the 40-second stimulus;
  `stimuli.json` records source duration, scaling and hashes. This is real
  recorded noise, not fresh non-repeating broadband noise.
- Ordinary recording startup transients are excluded from performance windows;
  full-capture peaks are retained for safety validation.

## Settings and calibration

Host master was 50%, checked every 0.5 seconds after playback opened; each mono
stimulus was peak-normalized to 0.02 FS. Reference/error gains were 1.0/0.5.
The common DAC limiter was 65536 Q23 and external guard was 58982 Q23.
FxLMS output gain was -131072 Q23; anc-engine output was +131072 Q23
(magnitude 0.015625). Opposite polarities follow their existing update conventions.
Engine mu was its default 24576 Q15 and objective 0. Engine hardware raw-error
protection remained active. Reference-only used direct DAC mapping, enable
8388607 and its existing frozen 256-tap Q29 FIR, ramp step 64, plus its internal
pre-limiter protection. The error mic never updates reference-only coefficients.

Two fresh 20-second secondary-path identification probes at +131072 Q23 passed.
Tap correlation was **{c['repeat_tap_correlation']:.6f}**, relative L2 difference
**{100*c['relative_l2_difference']:.2f}%**. Both adaptive cores used
`identify_b_shat.hex`; engine identification gain/error gain were 0.015625/0.5.
This checks online estimate repeatability, not an independent physical-path fit.
Reference-only retained its existing filter; it was not redesigned on these
recordings. Thus this compares the current configurations, not optimally tuned
versions of each algorithm.

## Evidence and reproduction

`run_test.py` acquires guarded captures and always stops host playback and mutes
output in cleanup. It refuses to overwrite `results.json`. `guard_capture.py`
is the ANC3-version-specific external DAC guard. `analyze.py` computes paired
levels, ANC-off alignment quality, drift adjustment and spectral plots.
`write_report.py` generates this report. Raw microphone WAVs, markers, guard
reports and host-volume samples are preserved. `comparison.png` shows adjusted band estimates and raw
paired total AC levels; `error_spectra.png` shows error spectra; `summary.csv` includes
adjusted estimates and repetitions. Use `analysis.json` for per-trial details.

ANC3 remains loaded with output gain 0 and mute 1. Playback is stopped.
No results were committed automatically.
'''
(P/'README.md').write_text(text)
print(text)
