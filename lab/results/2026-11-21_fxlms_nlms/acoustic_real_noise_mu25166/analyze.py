"""Real-noise NLMS analysis: each NLMS trial vs its two same-WAV bracketing ANC-off captures.

Windows and band follow ../acoustic/analyze.py: performance window 5-26 s (ANC on
3-27 s), off windows 1-2.5 s and 27.5-29 s, 180-1000 Hz, error mic (right channel).
Positive dB = reduction. Also reports total-band (50-4000 Hz) error reduction.
Baselines whose band level differs from their partner by more than 0.5 dB are
flagged; the trial then also reports the closer-to-median baseline only.
"""
from pathlib import Path
import json, csv, os
os.environ.setdefault('MPLCONFIGDIR', '/tmp/claude-1000/mpl')
import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, sosfiltfilt, welch
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

P = Path(__file__).resolve().parent; FS = 24000
R = json.loads((P / 'results.json').read_text())
BANDS = {'band': butter(4, [180, 1000], btype='bandpass', fs=FS, output='sos'),
         'wide': butter(4, [50, 4000], btype='bandpass', fs=FS, output='sos')}
ON = slice(5 * FS, 26 * FS); OFFW = np.r_[np.arange(FS, int(2.5 * FS)), np.arange(int(27.5 * FS), 29 * FS)]
cache = {}
def lv(label, side='right', band='band'):
    k = (label, side, band)
    if k not in cache:
        fs, x = wavfile.read(P / (label + '_' + side + '.wav')); assert fs == FS
        b = sosfiltfilt(BANDS[band], x.astype(float) / 2**31)
        cache[k] = {'on': float(np.std(b[ON])), 'offwin': float(np.std(b[OFFW]))}
    return cache[k]
db = lambda a, b: float(20 * np.log10(a / b))
pw = lambda ls, f: float(np.sqrt(np.mean([f(l) ** 2 for l in ls])))

rows = []
for rep, order in R['schedule'].items():
    for name in order:
        lab = lambda ph: f'{name}_{rep}_{ph}'
        t = lab('nlms'); r = R['runs'].get(t)
        if r is None: continue
        row = {'rep': rep, 'wav': name, 'label': t, 'valid': r['valid']}
        if not r['valid']: rows.append(row); continue
        offs = [lab(p) for p in ('off0', 'off1') if R['runs'].get(lab(p), {}).get('valid')]
        b_on = pw(offs, lambda l: lv(l)['on']); b_off = pw(offs, lambda l: lv(l)['offwin'])
        T = lv(t)
        row.update(baselines=offs,
                   raw_band_db=db(b_on, T['on']),
                   off_window_shift_db=db(T['offwin'], b_off),
                   bracket_drift_db=db(lv(offs[-1])['on'], lv(offs[0])['on']) if len(offs) == 2 else None,
                   within_trial_db=db(T['offwin'], T['on']),
                   wide_raw_db=db(pw(offs, lambda l: lv(l, band='wide')['on']), lv(t, band='wide')['on']),
                   ref_band_change_db=db(lv(t, 'left')['on'], pw(offs, lambda l: lv(l, 'left')['on'])),
                   raw_peaks=r['raw_peaks'], guard_dac_peak=r['guard'].get('max_dac_peak_q23'),
                   nlms={k: r['markers'].get(k) for k in ('fxlms_update', 'fxlms_nlms_mu_q23', 'fxlms_nlms_gain_q19', 'fxlms_xf_power_q23')})
        row['off_adjusted_band_db'] = row['raw_band_db'] + row['off_window_shift_db']
        row['disturbed_bracket'] = row['bracket_drift_db'] is not None and abs(row['bracket_drift_db']) > 0.5
        fs, e = wavfile.read(P / (t + '_right.wav')); fs, e0 = wavfile.read(P / (offs[0] + '_right.wav'))
        f, p1 = welch(e.astype(float)[ON] / 2**31, FS, nperseg=FS); _, p0 = welch(e0.astype(float)[ON] / 2**31, FS, nperseg=FS)
        row['_psd'] = (f, p0, p1)
        rows.append(row)

wavs = list(R['settings']['sources'])
summary = {}
for w in wavs:
    v = [r for r in rows if r['wav'] == w and r['valid']]
    summary[w] = {k: [x[k] for x in v] for k in ('raw_band_db', 'off_adjusted_band_db', 'within_trial_db', 'wide_raw_db', 'bracket_drift_db')}
    for k in ('raw_band_db', 'off_adjusted_band_db', 'within_trial_db', 'wide_raw_db'):
        summary[w][k + '_median'] = float(np.median(summary[w][k])) if summary[w][k] else None
out = {'complete': R['complete'], 'disabled': R['disabled'], 'calibration_repeatability': R['calibration'].get('repeatability'),
       'trials': [{k: v for k, v in r.items() if k != '_psd'} for r in rows], 'summary': summary,
       'notes': 'raw_band_db: bracketing same-WAV off 5-26 s band RMS vs trial. off_adjusted adds the trial-vs-baseline off-window shift. within_trial: trial off windows vs its own ANC-on window. wide = 50-4000 Hz. Positive = reduction.'}
(P / 'analysis.json').write_text(json.dumps(out, indent=2) + '\n')
with open(P / 'summary.csv', 'w', newline='') as fh:
    wr = csv.writer(fh); keys = ('raw_band_db', 'off_adjusted_band_db', 'within_trial_db', 'wide_raw_db', 'bracket_drift_db', 'ref_band_change_db')
    wr.writerow(['rep', 'wav', 'valid', *keys])
    for r in rows: wr.writerow([r['rep'], r['wav'], r['valid']] + [('%.2f' % r[k] if isinstance(r.get(k), float) else '') for k in keys])

fig, ax = plt.subplots(1, 2, figsize=(13, 4), constrained_layout=True); xs = np.arange(len(wavs))
for j, rep in enumerate(R['schedule']):
    v = [next((r['off_adjusted_band_db'] for r in rows if r['wav'] == w and r['rep'] == rep and r['valid']), np.nan) for w in wavs]
    ax[0].bar(xs + (j - .5) * .38, v, .38, label=rep)
ax[0].axhline(0, color='k', lw=.6); ax[0].set(xticks=xs, xticklabels=wavs, ylabel='180-1000 Hz reduction (dB)', title='NLMS mu '+str(R['settings']['fxlms_nlms_mu_q23'])+', off-window adjusted'); ax[0].legend()
for r in rows:
    if r['valid'] and r['rep'] == 'r1':
        f, p0, p1 = r['_psd']; l, = ax[1].semilogy(f, p0, lw=.7, alpha=.6); ax[1].semilogy(f, p1, color=l.get_color(), label=r['wav'])
ax[1].set(xlim=(100, 1500), xlabel='Hz', ylabel='error PSD', title='r1: off (thin) vs NLMS (thick)'); ax[1].legend()
fig.savefig(P / 'comparison.png', dpi=150)
print(json.dumps({w: {k: v for k, v in s.items() if k.endswith('median')} for w, s in summary.items()}, indent=1))
for r in rows:
    print(r['rep'], r['wav'], 'valid' if r['valid'] else 'INVALID',
          *('%s=%.2f' % (k, r[k]) for k in ('raw_band_db', 'off_adjusted_band_db', 'within_trial_db', 'wide_raw_db', 'bracket_drift_db', 'ref_band_change_db') if isinstance(r.get(k), float)),
          'dac=%s' % r.get('guard_dac_peak'), 'DISTURBED' if r.get('disturbed_bracket') else '')
