"""FxLMS NLMS mu-sweep analysis (copied from ../acoustic/analyze.py). FxLMS NLMS acoustic analysis (copied from ../../2026-11-21_fxlms_gain_polarity/analyze.py): each active trial vs its bracketing ANC-off baselines.
Adds the NLMS telemetry recorded in each trial's markers.

Windows follow ../2026-11-17_anc3_real_noise/analyze.py: performance window 5-26 s
(ANC on is 3-27 s), off windows 1-2.5 s and 27.5-29 s. Band 180-1000 Hz on the
error mic (right channel). Positive dB = reduction. No waveform alignment: these are
long-window level comparisons.
"""
from pathlib import Path
import json,csv,os
os.environ.setdefault('MPLCONFIGDIR','/tmp/claude-1000/mpl')
import numpy as np
from scipy.io import wavfile
from scipy.signal import butter,sosfiltfilt,welch
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
P=Path(__file__).resolve().parent;FS=24000
R=json.loads((P/'results.json').read_text())
sos=butter(4,[180,1000],btype='bandpass',fs=FS,output='sos')
ON=slice(5*FS,26*FS);OFFW=np.r_[np.arange(FS,int(2.5*FS)),np.arange(int(27.5*FS),29*FS)]
cache={}
def lv(label,side='right'):
 if (label,side) not in cache:
  fs,x=wavfile.read(P/(label+'_'+side+'.wav'));assert fs==FS;b=sosfiltfilt(sos,x.astype(float)/2**31)
  cache[label,side]={'on':float(np.std(b[ON])),'offwin':float(np.std(b[OFFW]))}
 return cache[label,side]
db=lambda a,b:float(20*np.log10(a/b))
rows=[];baselines=[]
for rep,sched in R['schedule'].items():
 for i,core in enumerate(sched):
  label='noise_'+rep+'_'+core;r=R['runs'].get(label)
  if r is None:continue
  if core.startswith('off'):
   if r['valid']:baselines.append({'rep':rep,'label':label,'order':i,'err_band_rms':lv(label)['on'],'ref_band_rms':lv(label,'left')['on']})
   continue
  row={'rep':rep,'core':core,'label':label,'valid':r['valid']}
  if not r['valid']:rows.append(row);continue
  pre,post=['noise_'+rep+'_'+sched[i-1],'noise_'+rep+'_'+sched[i+1] if i+1<len(sched) else None]
  offs=[l for l in (pre,post) if l and R['runs'].get(l,{}).get('valid')]
  # Baseline = power average of the bracketing off captures.
  base_on=float(np.sqrt(np.mean([lv(l)['on']**2 for l in offs])));base_off=float(np.sqrt(np.mean([lv(l)['offwin']**2 for l in offs])))
  t=lv(label)
  row.update(baselines=offs,raw_band_db=db(base_on,t['on']),off_window_shift_db=db(t['offwin'],base_off),
   bracket_drift_db=db(lv(offs[-1])['on'],lv(offs[0])['on']) if len(offs)==2 else None,
   within_trial_db=db(t['offwin'],t['on']),
   ref_band_change_db=db(lv(label,'left')['on'],float(np.sqrt(np.mean([lv(l,'left')['on']**2 for l in offs])))),
   raw_peak_ref=r['raw_peaks']['left'],raw_peak_err=r['raw_peaks']['right'],
   guard_dac_peak=r['guard'].get('max_dac_peak_q23'),
   nlms={k:r['markers'].get(k) for k in ('fxlms_update','fxlms_nlms_mu_q23','fxlms_nlms_gain_q19','fxlms_xf_power_q23')})
  row['off_adjusted_band_db']=row['raw_band_db']+row['off_window_shift_db']
  fs,e=wavfile.read(P/(label+'_right.wav'));e=e.astype(float)/2**31
  fs,e0=wavfile.read(P/(offs[0]+'_right.wav'));e0=e0.astype(float)/2**31
  f,p1=welch(e[ON],FS,nperseg=FS);_,p0=welch(e0[ON],FS,nperseg=FS);row['_psd']=(f,p0,p1)
  rows.append(row)
cores=['nlms_mu83886','nlms_mu125829','nlms_mu167772','nlms_mu209715']
summary={c:{k:[r[k] for r in rows if r['core']==c and r['valid']] for k in ('raw_band_db','off_adjusted_band_db','within_trial_db')} for c in cores}
for c in cores:
 for k in list(summary[c]):v=summary[c][k];summary[c][k+'_median']=float(np.median(v)) if v else None
bl=[b['err_band_rms'] for b in baselines]
out={'complete':R['complete'],'disabled':R['disabled'],'calibration_repeatability':R['calibration'].get('repeatability'),
 'baselines':baselines,'baseline_spread_db':db(max(bl),min(bl)) if bl else None,
 'trials':[{k:v for k,v in r.items() if k!='_psd'} for r in rows],'summary':summary,
 'notes':'raw_band_db: bracketing-off 5-26 s band RMS vs trial 5-26 s. off_adjusted adds the trial-vs-baseline off-window level shift. within_trial_db: trial off windows vs its own ANC-on window (independent of baselines, but mixes pre/post edges). Positive = reduction.'}
(P/'analysis.json').write_text(json.dumps(out,indent=2)+'\n')
with open(P/'summary.csv','w',newline='') as f:
 w=csv.writer(f);w.writerow(['rep','core','valid','raw_band_db','off_adjusted_band_db','within_trial_db','bracket_drift_db','ref_band_change_db'])
 for r in rows:w.writerow([r['rep'],r['core'],r['valid']]+[('%.2f'%r[k] if isinstance(r.get(k),float) else '') for k in ('raw_band_db','off_adjusted_band_db','within_trial_db','bracket_drift_db','ref_band_change_db')])
fig,ax=plt.subplots(1,3,figsize=(15,4),constrained_layout=True)
xs=np.arange(len(cores))
for k,(key,lab) in enumerate([('raw_band_db','raw vs bracketing off'),('off_adjusted_band_db','off-window adjusted'),('within_trial_db','within-trial off vs on')]):
 for j,rep in enumerate(R['schedule']):
  v=[next((r[key] for r in rows if r['core']==c and r['rep']==rep and r['valid']),np.nan) for c in cores]
  ax[0 if k==0 else 1 if k==1 else 2].bar(xs+(j-.5)*.38,v,.38,label=rep)
 a=ax[k];a.axhline(0,color='k',lw=.6);a.set(xticks=xs,xticklabels=['0.01','0.015','0.02','0.025'],ylabel='180-1000 Hz reduction (dB)',title=lab);a.legend()
fig.savefig(P/'comparison.png',dpi=150)
fig,ax=plt.subplots(1,2,figsize=(13,4),constrained_layout=True)
ax[0].plot([b['err_band_rms']*100 for b in baselines],'o-',label='error');ax[0].plot([b['ref_band_rms']*100 for b in baselines],'s-',label='reference')
ax[0].set(xticks=range(len(baselines)),xticklabels=[b['label'].replace('noise_','') for b in baselines],ylabel='band RMS (% FS)',title='ANC-off baselines in run order');ax[0].legend();ax[0].tick_params(axis='x',rotation=45)
for r in rows:
 if r['valid'] and r['rep']=='r1' and r.get('_psd'):
  f,p0,p1=r['_psd'];ax[1].semilogy(f,p1,label=r['core'])
if any(r['valid'] for r in rows):ax[1].semilogy(f,p0,'k',lw=.8,label='off (r1)')
ax[1].set(xlim=(100,1500),xlabel='Hz',ylabel='error PSD',title='Error-mic spectra, repetition 1');ax[1].legend()
fig.savefig(P/'baselines_spectra.png',dpi=150)
print(json.dumps({'summary':summary,'baseline_spread_db':out['baseline_spread_db'],'disabled':R['disabled']},indent=1))
for r in rows:print(r['rep'],r['core'],'valid' if r['valid'] else 'INVALID',*('%s=%.2f'%(k,r[k]) for k in ('raw_band_db','off_adjusted_band_db','within_trial_db','ref_band_change_db') if isinstance(r.get(k),float)))
