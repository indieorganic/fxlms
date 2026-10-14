"""Analyze raw stereo captures; positive reduction means quieter at error mic.

Tone RMS integrates Welch PSD over nominal tone +/-5 Hz (1 Hz bins), which
tolerates independent host/FPGA sample clocks. Also measure full-band AC RMS,
off-baseline drift, reference change, out-of-band energy and ADC clipping.
"""
import csv
import json
from pathlib import Path
import numpy as np
from scipy.io import wavfile
from scipy.signal import welch
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

HERE = Path(__file__).resolve().parent
report = json.loads((HERE/'summary.json').read_text())
cores = ('fxlms','aurras','engine')
fs = 24000

def read(name, side):
    rate, values = wavfile.read(HERE/(name+'_'+side+'.wav'))
    assert rate == fs and values.dtype == np.int32 and len(values) == 432000
    return values.astype(float)/2147483648

def metrics(v, hz):
    f,p = welch(v,fs,nperseg=fs,noverlap=fs//2)
    mask = abs(f-hz)<=5
    return {'ac_rms':float(np.std(v)), 'tone_rms':float(np.sqrt(p[mask].sum())),
            'above_2khz_rms':float(np.sqrt(p[f>=2000].sum())),
            'dominant_hz':float(f[np.argmax(p)]), 'peak_fs':float(max(abs(v)))}

def db(a,b):
    return float(20*np.log10(max(a,1e-15)/max(b,1e-15)))

results=[]
convergence, ca = plt.subplots(9,3,figsize=(15,22),sharex=True,constrained_layout=True)
spectra, sa = plt.subplots(9,3,figsize=(15,22),sharex=True,constrained_layout=True)
for trial in report['trials']:
    hz, core, name = trial['frequency_hz'],trial['core'],trial['name']
    if trial.get('capture_error'):
        results.append(dict(frequency_hz=hz,core=core,valid_anc=False,
            error_tone_reduction_db=None,error_ac_rms_reduction_db=None,
            error_off_post_pre_db=None,above_2khz_change_db=None,
            guard_tripped=trial['guard']['tripped'],output_gain_q23=trial['gain_q23'],
            dac_output_observed=trial['guard']['max_dac_peak_q23']>0,
            capture_error=trial['capture_error']))
        i,j=hz//100-2,cores.index(core)
        for axes in (ca,sa):
            axes[i,j].set_title(f'{hz} Hz {core}: capture rejected')
            axes[i,j].set_facecolor('#ffe6e6')
        continue
    first,last = (int(trial['markers'][k]) for k in ('anc_first_frame','anc_last_frame'))
    # A guard can shorten the hardware ANC interval. Keep diagnostic windows
    # at the planned times and never report attenuation for a guarded run.
    analysis_end = first + report['anc_seconds']*fs if trial['guard']['tripped'] else last
    windows={'off':slice(first-60000,first-12000),
             'early':slice(first+12000,first+60000),
             'late':slice(analysis_end-60000,analysis_end-12000),
             'post':slice(analysis_end+12000,analysis_end+60000)}
    error,ref=read(name,'right'),read(name,'left')
    em={k:metrics(error[s],hz) for k,s in windows.items()}
    rm={k:metrics(ref[s],hz) for k,s in windows.items()}
    row={'frequency_hz':hz,'core':core,'valid_anc':trial['valid_anc'],
         'error_tone_reduction_db':db(em['off']['tone_rms'],em['late']['tone_rms']),
         'error_ac_rms_reduction_db':db(em['off']['ac_rms'],em['late']['ac_rms']),
         'early_tone_reduction_db':db(em['off']['tone_rms'],em['early']['tone_rms']),
         'error_off_post_pre_db':db(em['post']['tone_rms'],em['off']['tone_rms']),
         'ref_on_off_change_db':db(rm['late']['tone_rms'],rm['off']['tone_rms']),
         'above_2khz_change_db':db(em['late']['above_2khz_rms'],em['off']['above_2khz_rms']),
         'late_dominant_hz':em['late']['dominant_hz'],
         'error_clipped_samples':trial['channels']['right']['clipped'],
         'ref_clipped_samples':trial['channels']['left']['clipped'],
         'guard_tripped':trial['guard']['tripped'],'output_gain_q23':trial['gain_q23'],
         'dac_output_observed':trial['guard']['max_dac_peak_q23']>0,
         'observed_dac_peak_fs':trial['guard']['max_dac_peak_q23']/8388608,
         'engine_telemetry':{k:int(v) for k,v in trial['markers'].items() if k.startswith('engine_')},
         'error_windows':em,'reference_windows':rm}
    row['reference_normalized_tone_reduction_db']=row['error_tone_reduction_db']+row['ref_on_off_change_db']
    if not trial['valid_anc']:
        for key in ('error_tone_reduction_db','error_ac_rms_reduction_db',
                    'early_tone_reduction_db','reference_normalized_tone_reduction_db',
                    'ref_on_off_change_db','above_2khz_change_db'):
            row[key] = None
    results.append(row)
    i,j=hz//100-2,cores.index(core)
    ax=ca[i,j]
    chunks=error.reshape(-1,2400)
    ax.plot((np.arange(len(chunks))+.5)*.1,20*np.log10(np.maximum(np.std(chunks,axis=1),1e-12)))
    ax.axvspan(first/fs,last/fs,alpha=.15,color='green')
    if trial['guard']['tripped']:
        # Guard timestamps are relative to command launch, not frame zero.
        ax.set_facecolor('#ffe6e6')
    ax.set(title=f'{hz} Hz {core}'+(' — guarded' if trial['guard']['tripped'] else ''),ylabel='Error RMS (dBFS)')
    ax.grid(alpha=.2)
    ax=sa[i,j]
    for w,label in [('off','Before'),('late','Late ANC')]:
        if w=='late' and trial['guard']['tripped']: label='Late capture (guarded)'
        f,p=welch(error[windows[w]],fs,nperseg=fs)
        ax.plot(f,10*np.log10(p+1e-20),label=label,linewidth=.7)
    ax.set(xscale='log',xlim=(100,12000),title=f'{hz} Hz {core}',ylabel='PSD (dBFS/Hz)')
    ax.grid(alpha=.2)
    if i==0: ax.legend()
for ax in ca[-1]: ax.set_xlabel('Time (s)')
for ax in sa[-1]: ax.set_xlabel('Frequency (Hz)')
convergence.savefig(HERE/'convergence.png',dpi=140)
spectra.savefig(HERE/'spectra.png',dpi=140)
plt.close(convergence);plt.close(spectra)
fig, axes=plt.subplots(2,2,figsize=(12,8),constrained_layout=True)
for core in cores:
    rows=[r for r in results if r['core']==core]
    curve_label=core
    if rows and not any(r.get('dac_output_observed') for r in rows):
        curve_label += ' (no DAC output observed)'
    elif rows and max(r.get('observed_dac_peak_fs') or 0 for r in rows)<1e-5:
        curve_label += ' (negligible DAC output)'
    for ax,key,title in zip(axes.flat,
            ('error_tone_reduction_db','error_ac_rms_reduction_db','error_off_post_pre_db','above_2khz_change_db'),
            ('Error tone reduction (positive = quieter)','Error AC RMS reduction (positive = quieter)',
             'ANC-off baseline drift (post / pre)','Error above 2 kHz change (positive = louder)')):
        ax.plot([r['frequency_hz'] for r in rows],
                [r[key] if r['valid_anc'] else np.nan for r in rows],'-o',label=curve_label)
        ax.axhline(0,color='gray',linewidth=.7)
        ax.set(title=title,xlabel='Host tone (Hz)',ylabel='dB',xticks=list(range(200,1001,100)))
        ax.grid(alpha=.2);ax.legend()
fig.suptitle('Three-core single-tone sweep — measured settings, one trial per point')
fig.savefig(HERE/'tone_sweep.png',dpi=160)
output={'analysis':'Equal 2-second pre/late/post windows, excluding 0.5 s next to transitions. Tone RMS: Welch PSD +/-5 Hz, 1 Hz bins. Positive reduction means quieter. Invalid/guarded captures omitted from summary curves.',
        'results':results}
(HERE/'analysis.json').write_text(json.dumps(output,indent=2)+'\n')
columns=list(dict.fromkeys(k for row in results for k,v in row.items() if not isinstance(v,dict)))
with (HERE/'summary.csv').open('w',newline='') as f:
    writer=csv.DictWriter(f,fieldnames=columns,extrasaction='ignore');writer.writeheader();writer.writerows(results)
print('Hz core tone_dB rms_dB baseline_drift_dB valid')
for r in results:
    print(r['frequency_hz'],r['core'],*(f'{r[k]:+.2f}' if r[k] is not None else 'GUARDED' for k in ('error_tone_reduction_db','error_ac_rms_reduction_db','error_off_post_pre_db')),r['valid_anc'])
