"""Summarize guarded TCAR trials against per-core matched OFF replays."""
import os
os.environ.setdefault('MPLCONFIGDIR','/tmp/tcar-mpl')
from pathlib import Path
import json,hashlib
import numpy as np
from scipy.io import wavfile
from scipy.signal import welch
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
P=Path(__file__).resolve().parent;A=P/'acoustic';FS=24000
r=json.loads((A/'summary.json').read_text())
fig,axs=plt.subplots(3,2,figsize=(13,11));rows=[]
def read(p):
 fs,x=wavfile.read(p);assert fs==FS
 return x.astype(float)/2**(x.dtype.itemsize*8-1)
for axrow,core in zip(axs,('fxlms','engine','aurras')):
 ts=[t for t in r['trials'] if t['core']==core]
 if not ts:
  axrow[0].set_title(core+': not run');continue
 t=ts[-1];name=t['name']
 row=dict(core=core,valid=t['valid'],guard=t['guard'],matched_reduction_db=t.get('matched_reduction_db'),matched_reference_change_db=t.get('matched_reference_change_db'),performance_pass=t.get('performance_pass'),markers=t['markers'],peak_by_channel={k:v['peak'] for k,v in t['channels'].items()});rows.append(row)
 if not t['valid']:
  axrow[0].set_title(core+': INVALID (diagnostic only)');continue
 start,end=int(t['markers']['anc_first_frame']),int(t['markers']['anc_last_frame'])
 off=read(A/(name+'_off_right.wav'));on=read(A/(name+'_right.wav'))
 for label,x in [('Matched OFF',off),('ANC trial',on)]:
  n=len(x)//6000;v=x[:n*6000].reshape(n,6000);rms=np.std(v,axis=1)
  axrow[0].plot((np.arange(n)+.5)*.25,20*np.log10(np.maximum(rms,1e-20)),label=label)
  f,p=welch(x[end-48000:end],FS,nperseg=FS)
  axrow[1].plot(f,10*np.log10(p+1e-30),label=label)
 axrow[0].axvspan(start/FS,end/FS,color='green',alpha=.08);axrow[0].set_title(core+' error RMS; shaded ANC enabled');axrow[0].set_ylabel('dBFS');axrow[0].set_xlabel('Seconds from capture start')
 axrow[1].set_title(core+' error PSD, final 2 seconds of ANC');axrow[1].set_xlim(100,1200);axrow[1].set_xlabel('Hz');axrow[1].set_ylabel('dB FS²/Hz')
 for ax in axrow:ax.grid(alpha=.3);ax.legend()
fig.tight_layout();fig.savefig(P/'tcar_comparison.png',dpi=150)
(P/'comparison.json').write_text(json.dumps(rows,indent=2)+'\n')
print(json.dumps([{k:v for k,v in row.items() if k!='markers'} for row in rows],indent=2))
