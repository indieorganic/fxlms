"""Final-eight-second matched real-noise comparison, valid captures only."""
import os
os.environ.setdefault('MPLCONFIGDIR','/tmp/real-noise-analysis-mpl')
from pathlib import Path
import json,csv,numpy as np
from scipy.io import wavfile
from scipy.signal import welch
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
P=Path(__file__).resolve().parent;A=P/'acoustic';FS=24000
r=json.loads((A/'summary.json').read_text());rows=[];fig,axs=plt.subplots(4,2,figsize=(12,13))
def read(path):
 fs,x=wavfile.read(path);assert fs==FS
 return x.astype(float)/2**(x.dtype.itemsize*8-1)
for axrow,t in zip(axs,r['trials']):
 d=dict(excerpt=t['stimulus'],core=t['core'],valid=t['valid'],guard=t['guard'])
 if not t['valid']:
  axrow[0].set_title(t['name']+' INVALID');rows.append(d);continue
 d['reduction_db']=t['matched_reduction_db'];d['reference_change_db']=t['matched_reference_change_db'];d['performance_pass']=t['performance_pass'];rows.append(d)
 a,b=int(t['markers']['anc_first_frame']),int(t['markers']['anc_last_frame'])
 for label,suffix in [('OFF','_off_right.wav'),('ANC trial','_right.wav')]:
  x=read(A/(t['name']+suffix));q=x[:len(x)//6000*6000].reshape(-1,6000)
  axrow[0].plot((np.arange(len(q))+.5)/4,20*np.log10(np.maximum(np.std(q,axis=1),1e-20)),label=label)
  f,p=welch(x[b-192000:b],FS,nperseg=FS);axrow[1].plot(f,10*np.log10(p+1e-30),label=label)
 axrow[0].axvspan(a/FS,b/FS,color='green',alpha=.08);axrow[0].axvspan((b-192000)/FS,b/FS,color='blue',alpha=.08)
 axrow[0].set(title=t['name']+'; blue = scored window',xlabel='Capture seconds',ylabel='Error RMS (dBFS)')
 axrow[1].set(title='Matched final 8-second spectra',xlim=(100,1200),xlabel='Hz',ylabel='PSD dB FS²/Hz')
 for ax in axrow:ax.legend();ax.grid(alpha=.3)
fig.tight_layout();fig.savefig(P/'real_noise_comparison.png',dpi=150)
(P/'analysis.json').write_text(json.dumps(rows,indent=2)+'\n')
with (P/'results.csv').open('w') as f:
 w=csv.writer(f,lineterminator='\n');w.writerow(['excerpt','core','valid','overall_reduction_db','180_1000_reduction_db','180_300_reduction_db','4k_12k_reduction_db','reference_180_1000_change_db'])
 for d in rows:
  m=d.get('reduction_db',{});w.writerow([d['excerpt'],d['core'],d['valid'],*[m.get(k,'') for k in ('ac_rms','injected','low_band','high')],d.get('reference_change_db',{}).get('injected','')])
print(json.dumps(rows,indent=2))
