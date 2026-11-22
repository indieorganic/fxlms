"""Compare paired error-mic levels; align only using ANC-off reference windows."""
from pathlib import Path
import json,csv
import numpy as np
from scipy.io import wavfile
from scipy.signal import butter,sosfiltfilt,correlate,welch
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
P=Path(__file__).resolve().parent;FS=24000
R=json.loads((P/'results.json').read_text());rows=[]
def wave(label,side):
 fs,x=wavfile.read(P/(label+'_'+side+'.wav'));assert fs==FS;return x.astype(float)/2**31
sos=butter(4,[180,1000],btype='bandpass',fs=FS,output='sos')
def band(x):return sosfiltfilt(sos,x)
def align(x0,x):
 a=band(x0);b=band(x);lags=[];corrs=[]
 for start,end in [(1,2.6),(27.4,29)]:
  i=int(start*FS);j=int(end*FS);rad=int(.6*FS)
  cc=correlate(a[i-rad:j+rad],b[i:j],mode='valid',method='fft');k=int(np.argmax(cc));lag=k-rad
  lags.append(lag);corrs.append(float(np.corrcoef(a[i+lag:j+lag],b[i:j])[0,1]))
 drift=(lags[1]-lags[0])/(26.4*FS)*1e6
 ok=min(corrs)>.7 and abs(drift)<100
 idx=np.arange(len(x));q=idx+lags[0]+(idx-1.8*FS)*(lags[1]-lags[0])/(26.4*FS)
 return q,{'usable':bool(ok),'lags_samples':lags,'off_window_correlations':corrs,'drift_ppm':float(drift)}
for label,r in R['runs'].items():
 if label.endswith('_off'):continue
 name,rep,core=label.rsplit('_',2);baseline=name+'_'+rep+'_off';row={'pattern':name,'repeat':int(rep[1:]),'core':core,'valid':r['valid'],'label':label}
 if not r['valid']:
  row['reason']='Capture/guard/level/volume check failed';rows.append(row);continue
 x0=wave(baseline,'left');x=wave(label,'left');e0=wave(baseline,'right');e=wave(label,'right');q,alignment=align(x0,x);row['alignment']=alignment
 raw0=e0.copy()
 if alignment['usable']:e0=np.interp(q,np.arange(len(e0)),e0)
 # Exclude startup, adaptation entry and stop edges: same 21-second interval.
 sl=slice(5*FS,26*FS);be0=band(e0)[sl];be=band(e)[sl]
 row.update(band180_1000_db=float(20*np.log10(np.std(be0)/np.std(be))),total_ac_db=float(20*np.log10(np.std(e0[sl])/np.std(e[sl]))),unadjusted_band_db=float(20*np.log10(np.std(band(raw0)[sl])/np.std(be))),baseline_band_rms=float(np.std(be0)),on_band_rms=float(np.std(be)),raw_peak_ref=r['raw_peaks']['left'],raw_peak_err=r['raw_peaks']['right'])
 # Off-window correction separates session-level background drift from apparent reduction.
 off_idx=np.r_[np.arange(FS,int(2.5*FS)),np.arange(int(27.5*FS),29*FS)]
 rawb=band(raw0);onb=band(e)
 off_shift=float(20*np.log10(np.std(onb[off_idx])/np.std(rawb[off_idx])))
 row['off_window_level_shift_db']=off_shift
 row['off_adjusted_band_db']=row['unadjusted_band_db']+off_shift
 row['off_prepost_drift_db']=float(20*np.log10(np.std(onb[int(27.5*FS):29*FS])/np.std(onb[FS:int(2.5*FS)])))
 row['baseline_off_prepost_drift_db']=float(20*np.log10(np.std(rawb[int(27.5*FS):29*FS])/np.std(rawb[FS:int(2.5*FS)])))
 row['off_windows_match_within_1db']=abs(off_shift)<=1
 f,p0=welch(e0[sl],FS,nperseg=FS);_,p1=welch(e[sl],FS,nperseg=FS)
 np.savez_compressed(P/(label+'_psd.npz'),hz=f,off=p0,on=p1)
 rows.append(row)
summary=[]
for name in ['airplaneinterior','citynoise','citypark','factoryfan']:
 for core in ['reference','fxlms','engine']:
  rr=[r for r in rows if r['pattern']==name and r['core']==core and r['valid']]
  summary.append({'pattern':name,'core':core,'valid_repeats':len(rr),'aligned_repeats':sum(r['alignment']['usable'] for r in rr),'band180_1000_db':float(np.median([r['band180_1000_db'] for r in rr])) if rr else None,'total_ac_db':float(np.median([r['total_ac_db'] for r in rr])) if rr else None,'repeat_band_db':[r['band180_1000_db'] for r in rr],'off_adjusted_band_db':float(np.median([r['off_adjusted_band_db'] for r in rr])) if rr else None,'repeat_adjusted_band_db':[r['off_adjusted_band_db'] for r in rr],'off_matching_repeats':sum(r['off_windows_match_within_1db'] for r in rr)})
(P/'analysis.json').write_text(json.dumps({'rows':rows,'summary':summary,'positive_db':'noise reduction; negative means growth','window_seconds':[5,26],'alignment':'ANC-off reference windows only; unadjusted ratio if alignment quality fails'},indent=2)+'\n')
with (P/'summary.csv').open('w') as f:
 w=csv.DictWriter(f,fieldnames=summary[0]);w.writeheader();w.writerows(summary)
fig,axs=plt.subplots(1,2,figsize=(12,4),sharey=True)
for ax,key,title in zip(axs,['off_adjusted_band_db','total_ac_db'],['Off-window-adjusted estimate: 180–1000 Hz','Raw paired total AC level difference']):
 for j,core in enumerate(['reference','fxlms','engine']):
  yy=[r[key] if r[key] is not None else np.nan for r in summary if r['core']==core]
  ax.bar(np.arange(4)+(j-1)*.25,yy,width=.24,label=core)
 ax.axhline(0,color='k',linewidth=.7);ax.set_xticks(np.arange(4),['Airplane','City noise','City park','Factory fan']);ax.set_title(title);ax.set_ylabel('dB (positive = reduction)');ax.legend()
fig.tight_layout();fig.savefig(P/'comparison.png',dpi=160)
print(json.dumps(summary,indent=2))
fig,axs=plt.subplots(2,2,figsize=(12,7))
for ax,name in zip(axs.flat,['airplaneinterior','citynoise','citypark','factoryfan']):
 refs=[]
 for core in ['reference','fxlms','engine']:
  rr=[r for r in rows if r['pattern']==name and r['core']==core and r['valid']]
  if not rr:continue
  arrays=[np.load(P/(r['label']+'_psd.npz')) for r in rr];f=arrays[0]['hz'];refs.extend(a['off'] for a in arrays)
  ax.plot(f,10*np.log10(np.maximum(np.mean([a['on'] for a in arrays],axis=0),1e-20)),label=core)
 if refs:ax.plot(f,10*np.log10(np.maximum(np.mean(refs,axis=0),1e-20)),color='k',linewidth=1,label='paired ANC off')
 ax.set_xlim(100,1500);ax.set_title(name);ax.set_xlabel('Hz');ax.set_ylabel('Error PSD (dB FS²/Hz)');ax.legend()
fig.tight_layout();fig.savefig(P/'error_spectra.png',dpi=160)
