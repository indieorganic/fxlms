"""Matched multitone measurements; invalid captures remain diagnostic only."""
import os
os.environ.setdefault('MPLCONFIGDIR','/tmp/multitone-mpl')
from pathlib import Path
import json,csv
import numpy as np
from scipy.io import wavfile
from scipy.signal import welch
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
P=Path(__file__).resolve().parent;A=P/'acoustic';FS=24000
r=json.loads((A/'summary.json').read_text());stim=json.loads((P/'stimuli.json').read_text());rows=[]
def read(path):
 fs,x=wavfile.read(path);assert fs==FS
 return x.astype(float)/2**(x.dtype.itemsize*8-1)
def power(x,freqs):
 f,p=welch(x,FS,nperseg=FS);m=np.zeros(len(f),bool)
 for hz in freqs:m|=abs(f-hz)<=5
 return dict(combined=float(p[m].sum()),non_tone=float(p[(f>=180)&(f<=2600)&~m].sum()))
for t in r['trials']:
 freqs=stim[t['stimulus']]['frequencies_hz'];d=dict(tones=len(freqs),core=t['core'],valid=t['valid'],dac_peak_q23=t['guard']['max_dac_peak_q23'],guard_tripped=t['guard']['tripped'])
 if t['valid']:
  b=int(t['markers']['anc_last_frame']);off=read(A/(t['name']+'_off_right.wav'))[b-48000:b];on=read(A/(t['name']+'_right.wav'))[b-48000:b]
  po,pn=power(off,freqs),power(on,freqs)
  for key in po:d[key+'_reduction_db']=float(10*np.log10(max(po[key],1e-30)/max(pn[key],1e-30)))
  d['overall_reduction_db']=t['matched_reduction_db']['ac_rms'];d['high_reduction_db']=t['matched_reduction_db']['high']
  d['individual_tone_reduction_db']={str(hz):t['matched_reduction_db'][str(hz)+'hz'] for hz in freqs}
  d['reference_tone_change_db']={str(hz):t['matched_reference_change_db'][str(hz)+'hz'] for hz in freqs}
 rows.append(d)
(P/'analysis.json').write_text(json.dumps(rows,indent=2)+'\n')
flat=[{k:(json.dumps(v) if isinstance(v,dict) else v) for k,v in row.items()} for row in rows]
if flat:
 with (P/'results.csv').open('w') as f:
  keys=list(dict.fromkeys(k for x in flat for k in x));w=csv.DictWriter(f,fieldnames=keys,lineterminator='\n');w.writeheader();w.writerows(flat)
fig,axs=plt.subplots(1,2,figsize=(11,4))
for core in ('engine','fxlms'):
 ts=sorted([x for x in rows if x['core']==core and x['valid']],key=lambda x:x['tones'])
 if ts:
  for ax,key in zip(axs,('combined_reduction_db','overall_reduction_db')):ax.plot([x['tones'] for x in ts],[x[key] for x in ts],'o-',label=core)
for ax,title in zip(axs,('Combined injected-tone energy','Overall error RMS')):
 ax.set_title(title);ax.set_xlabel('Number of tones');ax.set_ylabel('Reduction (dB; positive = quieter)');ax.set_xticks([9,10,11,12]);ax.axhline(0,color='gray');ax.grid(alpha=.3);ax.legend()
fig.tight_layout();fig.savefig(P/'multitone_comparison.png',dpi=150)
print(json.dumps(rows,indent=2))
