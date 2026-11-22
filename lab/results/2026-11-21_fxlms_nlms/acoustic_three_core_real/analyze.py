"""Three-core real-noise analysis: each core trial vs its two immediately bracketing
same-WAV ANC-off captures (schedule off, A, off, B, off, C, off per WAV).

Windows follow ../acoustic/analyze.py: performance 5-26 s (ANC on 3-27 s), off windows
1-2.5 s and 27.5-29 s, 180-1000 Hz error mic (right). Also 50-4000 Hz. Positive = reduction.
Trials whose bracketing baselines differ by more than 0.5 dB are flagged 'disturbed'.
"""
from pathlib import Path
import json, csv, os
os.environ.setdefault('MPLCONFIGDIR', '/tmp/claude-1000/mpl')
import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, sosfiltfilt
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

P = Path(__file__).resolve().parent; FS = 24000
R = json.loads((P / 'results.json').read_text())
SOS = {'band': butter(4, [180, 1000], btype='bandpass', fs=FS, output='sos'),
       'wide': butter(4, [50, 4000], btype='bandpass', fs=FS, output='sos')}
ON = slice(5 * FS, 26 * FS); OFFW = np.r_[np.arange(FS, int(2.5 * FS)), np.arange(int(27.5 * FS), 29 * FS)]
cache = {}
def lv(label, side='right', band='band'):
    k = (label, side, band)
    if k not in cache:
        fs, x = wavfile.read(P / f'{label}_{side}.wav'); assert fs == FS
        b = sosfiltfilt(SOS[band], x.astype(float) / 2**31)
        cache[k] = (float(np.std(b[ON])), float(np.std(b[OFFW])))
    return cache[k]
db = lambda a, b: float(20 * np.log10(a / b))
pw = lambda vals: float(np.sqrt(np.mean(np.square(vals))))

rows, baselines = [], []
for rep, per in R['schedule'].items():
    for name, sched in per.items():
        for i, ph in enumerate(sched):
            label = f'{name}_{rep}_{ph}'; r = R['runs'].get(label)
            if r is None: continue
            if ph.startswith('off'):
                if r['valid']: baselines.append({'rep': rep, 'wav': name, 'label': label, 'err_band': lv(label)[0]})
                continue
            row = {'rep': rep, 'wav': name, 'core': ph, 'label': label, 'valid': r['valid'], 'order': i // 2}
            if not r['valid']:
                row['guard'] = r['guard']; rows.append(row); continue
            offs = [f'{name}_{rep}_{sched[j]}' for j in (i - 1, i + 1) if 0 <= j < len(sched) and R['runs'].get(f'{name}_{rep}_{sched[j]}', {}).get('valid')]
            t_on, t_off = lv(label)
            row.update(baselines=offs,
                       raw_band_db=db(pw([lv(l)[0] for l in offs]), t_on),
                       off_window_shift_db=db(t_off, pw([lv(l)[1] for l in offs])),
                       bracket_drift_db=db(lv(offs[-1])[0], lv(offs[0])[0]) if len(offs) == 2 else None,
                       within_trial_db=db(t_off, t_on),
                       wide_raw_db=db(pw([lv(l, band='wide')[0] for l in offs]), lv(label, band='wide')[0]),
                       ref_band_change_db=db(lv(label, 'left')[0], pw([lv(l, 'left')[0] for l in offs])),
                       guard_dac_peak=r['guard'].get('max_dac_peak_q23'), raw_peaks=r['raw_peaks'])
            row['off_adjusted_band_db'] = row['raw_band_db'] + row['off_window_shift_db']
            row['disturbed'] = row['bracket_drift_db'] is not None and abs(row['bracket_drift_db']) > 0.5
            rows.append(row)

wavs = list(R['settings']['sources']); cores = list(R['settings']['cores'])
summary = {}
for w in wavs:
    summary[w] = {}
    for c in cores:
        v = [r for r in rows if r['wav'] == w and r['core'] == c and r['valid']]
        d = {k: [x[k] for x in v] for k in ('off_adjusted_band_db', 'raw_band_db', 'within_trial_db', 'wide_raw_db')}
        d.update({k + '_median': (float(np.median(d[k])) if d[k] else None) for k in list(d)})
        d['n_valid'] = len(v); d['n_disturbed'] = sum(x['disturbed'] for x in v)
        summary[w][c] = d
overall = {c: float(np.median([r['off_adjusted_band_db'] for r in rows if r['core'] == c and r['valid']])) if any(r['core'] == c and r['valid'] for r in rows) else None for c in cores}
bl = [b['err_band'] for b in baselines]
out = {'complete': R['complete'], 'disabled': R['disabled'], 'calibration_repeatability': R['calibration'].get('repeatability'),
       'baseline_spread_db_per_wav': {w: db(max(b['err_band'] for b in baselines if b['wav'] == w), min(b['err_band'] for b in baselines if b['wav'] == w)) for w in wavs if any(b['wav'] == w for b in baselines)},
       'summary': summary, 'overall_median_off_adjusted_db': overall, 'trials': rows, 'baselines': baselines}
(P / 'analysis.json').write_text(json.dumps(out, indent=2) + '\n')
keys = ('raw_band_db', 'off_adjusted_band_db', 'within_trial_db', 'wide_raw_db', 'bracket_drift_db', 'ref_band_change_db')
with open(P / 'summary.csv', 'w', newline='') as fh:
    wr = csv.writer(fh); wr.writerow(['rep', 'wav', 'core', 'valid', *keys, 'guard_dac_peak'])
    for r in rows: wr.writerow([r['rep'], r['wav'], r['core'], r['valid']] + [('%.2f' % r[k] if isinstance(r.get(k), float) else '') for k in keys] + [r.get('guard_dac_peak', '')])

fig, ax = plt.subplots(figsize=(10, 4), constrained_layout=True); xs = np.arange(len(wavs)); wd = .8 / len(cores)
for k, c in enumerate(cores):
    med = [summary[w][c]['off_adjusted_band_db_median'] for w in wavs]
    ax.bar(xs + (k - 1) * wd, [m if m is not None else np.nan for m in med], wd, label=c)
    for w_i, w in enumerate(wavs):
        ax.plot([w_i + (k - 1) * wd] * len(summary[w][c]['off_adjusted_band_db']), summary[w][c]['off_adjusted_band_db'], 'k.', ms=5)
ax.axhline(0, color='k', lw=.6); ax.set(xticks=xs, xticklabels=wavs, ylabel='180-1000 Hz reduction (dB)', title='Same-session three-core comparison (bars median, dots repetitions)'); ax.legend()
fig.savefig(P / 'comparison.png', dpi=150)
print(json.dumps({'overall': overall, 'disabled': R['disabled'], 'baseline_spread': out['baseline_spread_db_per_wav'],
                  'per_wav': {w: {c: summary[w][c]['off_adjusted_band_db_median'] for c in cores} for w in wavs}}, indent=1))
for r in rows:
    print(r['rep'], r['wav'], r['core'], 'valid' if r['valid'] else 'INVALID',
          *('%s=%.2f' % (k, r[k]) for k in keys if isinstance(r.get(k), float)), 'dac=%s' % r.get('guard_dac_peak'), 'DISTURBED' if r.get('disturbed') else '')
