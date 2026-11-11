"""Repeatability of secondary and feedback IDs; retain absolute-delay limitation."""
from pathlib import Path
import json,numpy as np
import os
os.environ.setdefault('MPLCONFIGDIR','/tmp/path-calibration-mpl')
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
P=Path(__file__).resolve().parent;FS=24000
ids=json.loads((P/'identification.json').read_text());assert ids['complete']
def read(label):
 v=np.array([int(x,16) for x in (P/(label+'_shat.hex')).read_text().split()],dtype=np.int64);assert len(v)==750
 return np.where(v>=2**23,v-2**24,v)/2**23
f=np.fft.rfftfreq(16384,1/FS);r={};fig,axs=plt.subplots(2,2,figsize=(12,7))
for k,name in enumerate(('error','reference')):
 a=read(name);b=read(name+'_repeat');A=np.fft.rfft(a,16384);B=np.fft.rfft(b,16384);band=(f>=180)&(f<=3400);good=band&(abs(A)>max(abs(A[band]))/30)&(abs(B)>max(abs(B[band]))/30);ratio=B[good]/A[good]
 r[name]={'coefficient_correlation':float(np.corrcoef(a,b)[0,1]),'relative_l2_difference':float(np.linalg.norm(a-b)/np.linalg.norm(a)),'median_magnitude_difference_db':float(np.median(abs(20*np.log10(abs(ratio))))),'median_phase_difference_deg':float(np.median(abs(np.angle(ratio,deg=True)))),'first_peak_tap':int(np.argmax(abs(a))),'repeat_peak_tap':int(np.argmax(abs(b))),'comparison_band_hz':[180,3400],'deep_nulls_excluded':True}
 axs[k,0].plot(np.arange(750)/FS*1000,a,label='First');axs[k,0].plot(np.arange(750)/FS*1000,b,label='Repeat',alpha=.7);axs[k,0].set(title=name+' path',xlabel='Tap delay (ms)',ylabel='Q23 coefficient / 2^23')
 axs[k,1].plot(f,20*np.log10(abs(A)+1e-20),label='First');axs[k,1].plot(f,20*np.log10(abs(B)+1e-20),label='Repeat');axs[k,1].set(xlim=(180,3400),xlabel='Hz',ylabel='Model magnitude dB')
for ax in axs.flat:ax.grid(alpha=.3);ax.legend()
fig.tight_layout();fig.savefig(P/'path_repeatability.png',dpi=150)
(P/'path_repeatability.json').write_text(json.dumps(r,indent=2)+'\n');print(json.dumps(r,indent=2))
