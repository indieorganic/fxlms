from pathlib import Path
import json,sys
import numpy as np
from scipy.io import wavfile
from scipy.signal import butter,sosfiltfilt
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
P=Path(__file__).resolve().parent
rows=[];fs=24000;sos=butter(4,[180,1000],btype='bandpass',fs=fs,output='sos')
for a in sorted(P.glob('*_analysis/alignment.json')):
 name=a.parent.name.removesuffix('_analysis');al=json.loads(a.read_text());dec=json.loads((a.parent/'decode.json').read_text())
 def w(state,side):return wavfile.read(P/(name+'_'+state+'_'+side+'.wav'))[1].astype(float)/2**31
 d0=w('off','right');dn=w('on','right');idx=np.arange(len(dn));l0=al['pre_lag_samples'];l1=al['post_lag_samples'];lags=l0+(idx-1.75*fs)*(l1-l0)/(26.5*fs)
 if al['usable']:d0=np.interp(idx+lags,idx,d0)
 b0=sosfiltfilt(sos,d0);bn=sosfiltfilt(sos,dn)
 r={'name':name,'alignment_usable':al['usable'],'dac_mapping_mismatches':dec['steady_dac_alignment']['mismatches'],'latency_cycles':[dec['latency_cycles_min'],dec['latency_cycles_max']],'dac_peak_q23':dec['max_abs_dac_q23']}
 for title,start,end in [('steady',5,26),('last6',21,27)]:
  sl=slice(start*fs,end*fs)
  r[title+'_band_db']=float(20*np.log10(np.std(b0[sl])/np.std(bn[sl])))
  r[title+'_overall_db']=float(20*np.log10(np.std(d0[sl])/np.std(dn[sl])))
 r['attenuation_accepted']=al['usable'] and r['dac_mapping_mismatches']==0
 rows.append(r)
summary={}
for wave in ('airplaneinterior','citynoise','citypark','factoryfan'):
 good=[r for r in rows if r['name'].startswith(wave+'_r') and r['attenuation_accepted']]
 summary[wave]={'accepted_pairs':len(good)}
 for metric in ('steady_band_db','steady_overall_db','last6_band_db'):
  v=[r[metric] for r in good]
  if v:summary[wave][metric]={'median':float(np.median(v)),'min':min(v),'max':max(v)}
(P/'performance.json').write_text(json.dumps({'definition':'Positive dB means reduction. Steady window 5–26s, ANC active 3–27s. Unreliable reference alignment is not accepted as matched attenuation.','pairs':rows,'summary':summary},indent=2)+'\n')
if any(v['accepted_pairs'] for v in summary.values()):
 fig,ax=plt.subplots(figsize=(8,4));labels=[];vals=[];lo=[];hi=[]
 for key,v in summary.items():
  if v['accepted_pairs']:
   z=v['steady_band_db'];labels.append(key);vals.append(z['median']);lo.append(z['median']-z['min']);hi.append(z['max']-z['median'])
 ax.bar(labels,vals,yerr=[lo,hi],capsize=5);ax.axhline(0,color='black',lw=.8);ax.set_ylabel('Error-mic reduction, 180–1000 Hz (dB)');ax.set_title('Reference-only FIR: median and range of accepted pairs');fig.tight_layout();fig.savefig(P/'real_noise_reduction.png',dpi=160);plt.close(fig)
print(json.dumps(summary,indent=2))
