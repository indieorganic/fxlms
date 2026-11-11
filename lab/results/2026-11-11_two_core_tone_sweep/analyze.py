"""Summarize valid matched tone measurements; preserve invalid diagnostics."""
import os
os.environ.setdefault('MPLCONFIGDIR','/tmp/tone-sweep-mpl')
from pathlib import Path
import json,csv
import numpy as np
from scipy.io import wavfile
from scipy.signal import welch
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
P=Path(__file__).resolve().parent;A=P/'acoustic';FS=24000
r=json.loads((A/'summary.json').read_text());rows=[]
def read(path):
 fs,x=wavfile.read(path);assert fs==FS
 return x.astype(float)/2**(x.dtype.itemsize*8-1)
for t in r['trials']:
 hz=int(t['stimulus'][4:]);d=dict(hz=hz,core=t['core'],valid=t['valid'],dac_peak_q23=t['guard']['max_dac_peak_q23'],guard_tripped=t['guard']['tripped'])
 if t['valid']:
  m=t['matched_reduction_db'];ref=t['matched_reference_change_db'];d.update(tone_reduction_db=m[str(hz)+'hz'],overall_reduction_db=m['ac_rms'],high_reduction_db=m['high'],reference_tone_change_db=ref[str(hz)+'hz'])
  x=read(A/(t['name']+'_right.wav'));off=read(A/(t['name']+'_off_right.wav'));b=int(t['markers']['anc_last_frame'])
  def band(v):
   f,p=welch(v,FS,nperseg=FS);return np.sqrt(p[abs(f-hz)<=5].sum())
  d['off_tone_rms_fs']=float(band(off[b-48000:b]));d['on_tone_rms_fs']=float(band(x[b-48000:b]))
 rows.append(d)
(P/'analysis.json').write_text(json.dumps(rows,indent=2)+'\n')
if rows:
 with (P/'results.csv').open('w') as f:
  keys=list(dict.fromkeys(k for row in rows for k in row));w=csv.DictWriter(f,fieldnames=keys,lineterminator='\n');w.writeheader();w.writerows(rows)
fig,axs=plt.subplots(2,1,figsize=(10,8),sharex=True)
for core in ('engine','fxlms'):
 a=sorted([x for x in rows if x['core']==core and x['valid']],key=lambda x:x['hz'])
 if a:
  axs[0].plot([x['hz'] for x in a],[x['tone_reduction_db'] for x in a],'o-',label=core)
  axs[1].plot([x['hz'] for x in a],[x['overall_reduction_db'] for x in a],'o-',label=core)
for ax,label in zip(axs,('Tone reduction (dB)','Overall RMS reduction (dB)')):
 ax.axhline(0,color='gray',linewidth=1);ax.set_ylabel(label);ax.grid(alpha=.3);ax.legend()
axs[1].set_xlabel('Test tone (Hz)');axs[1].set_xticks(range(200,1001,100));fig.suptitle('Matched OFF versus ANC: positive means quieter');fig.tight_layout();fig.savefig(P/'tone_sweep.png',dpi=150)
print(json.dumps(rows,indent=2))
