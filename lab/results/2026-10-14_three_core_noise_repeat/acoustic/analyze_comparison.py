"""Summarize only valid acoustic trials; retain guard failures separately."""
from pathlib import Path
import os,json
os.environ.setdefault('MPLCONFIGDIR','/tmp/shared-anc-mpl')
import numpy as np
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from scipy.io import wavfile
from scipy.signal import welch
P=Path(__file__).resolve().parent;s=json.loads((P/'summary.json').read_text())
# Recompute the non-tone band excluding only tones actually injected in that
# stimulus. The runner's noise_only field excludes all five monitored tones.
for t in s['trials']:
 if not t['valid']:continue
 fs,e=wavfile.read(P/(t['name']+'_right.wav'));e=e.astype(float)/2**31
 a,b=int(t['markers']['anc_first_frame']),int(t['markers']['anc_last_frame'])
 tones=[300,440,600] if t['stimulus']=='noise2' else [int(t['stimulus'])]
 rms=[]
 for i,j in ((a-60000,a-12000),(b-48000,b)):
  f,p=welch(e[i:j],fs,nperseg=fs);mask=(f>=180)&(f<=1000)
  for hz in tones:mask&=abs(f-hz)>5
  rms.append(float(np.sqrt(p[mask].sum())))
 t['reduction_db']['injected_non_tone']=float(20*np.log10(max(rms[0],1e-20)/max(rms[1],1e-20)))
groups=[]
for stimulus in ('noise2',):
 for core in ('fxlms','engine','aurras'):
  trials=[t for t in s['trials'] if t['stimulus']==stimulus and t['core']==core and t['valid']]
  if not trials:continue
  metrics={}
  for key in trials[0]['reduction_db']:
   a=np.array([t['reduction_db'][key] for t in trials]);metrics[key]=dict(median=float(np.median(a)),min=float(a.min()),max=float(a.max()))
  recovery=[];reference=[]
  for t in trials:
   w=t['windows'];recovery.append(float(20*np.log10(w['after']['right']['ac_rms']/w['before']['right']['ac_rms'])));reference.append(float(20*np.log10(w['late']['left']['ac_rms']/w['before']['left']['ac_rms'])))
  groups.append(dict(stimulus=stimulus,core=core,valid_repetitions=len(trials),performance_passes=sum(t['performance_pass'] for t in trials),reduction_db=metrics,off_recovery_db=recovery,reference_change_db=reference))
report=dict(groups=groups,invalid_trials=[t['name'] for t in s['trials'] if not t['valid']],complete=s.get('complete',False),note='Positive reduction means lower error. Median and range across valid trials; no attenuation claimed for invalid captures.')
(P/'analysis.json').write_text(json.dumps(report,indent=2)+'\n')
fig,ax=plt.subplots(figsize=(8,5));axes=[ax]
for ax,stimulus in zip(axes,('noise2',)):
 for i,core in enumerate(('fxlms','engine','aurras')):
  group=next((g for g in groups if g['stimulus']==stimulus and g['core']==core),None)
  if not group:continue
  key=stimulus+'hz' if stimulus!='noise2' else 'ac_rms';v=group['reduction_db'][key]
  ax.bar(i,v['median'],color='tab:blue' if core=='engine' else 'tab:orange')
  ax.errorbar(i,v['median'],yerr=[[v['median']-v['min']],[v['max']-v['median']]],color='black',capsize=4)
  ax.text(i,v['median']+.5,f"{v['median']:.2f} dB\nn={group['valid_repetitions']}",ha='center')
 ax.set_xticks([0,1,2],['FxLMS','Engine','Aurras']);ax.set_title(stimulus+' Hz' if stimulus!='noise2' else 'Mixed noise: total RMS');ax.set_ylabel('Error reduction (dB)');ax.axhline(0,color='black');ax.grid(axis='y');ax.margins(y=.25)
fig.tight_layout();fig.savefig(P/'comparison.png',dpi=160)
print(json.dumps(report,indent=2))
