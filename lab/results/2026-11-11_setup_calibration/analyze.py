"""Calibration level, path repeatability, and waveform report."""
import os
os.environ.setdefault('MPLCONFIGDIR','/tmp/setup-calibration-mpl')
from pathlib import Path
import json,numpy as np
from scipy.io import wavfile
from scipy.signal import welch
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
P=Path(__file__).resolve().parent;FS=24000
lev=json.loads((P/'levels.json').read_text());ids=json.loads((P/'identification.json').read_text());assert ids['complete']
def read(path):
 fs,x=wavfile.read(path);assert fs==FS
 return x.astype(float)/2**(x.dtype.itemsize*8-1)
def coef(name):
 z=np.array([int(l.strip(),16) for l in (P/(name+'_shat.hex')).read_text().splitlines()]);assert len(z)==750
 return np.where(z>=2**23,z-2**24,z)/2**23
h=coef('error');hr=coef('error_repeat');hf=coef('reference');f=np.fft.rfftfreq(16384,1/FS);H=np.fft.rfft(h,16384);R=np.fft.rfft(hr,16384)
band=(f>=180)&(f<=3400);good=band&(abs(H)>abs(H[band]).max()/30)&(abs(R)>abs(R[band]).max()/30)
ratio=R[good]/H[good]
a={'error_shat_relative_l2_difference':float(np.linalg.norm(h-hr)/max(np.linalg.norm(h),1e-20)),'error_shat_correlation':float(np.corrcoef(h,hr)[0,1]),'error_repeat_magnitude_difference_median_db':float(np.median(abs(20*np.log10(abs(ratio))))),'error_repeat_phase_difference_median_deg':float(np.median(abs(np.angle(ratio,deg=True)))),'repeat_comparison_band_hz':[180,3400],'repeat_excludes_deep_response_nulls':True,'channels':{}}
fig,axs=plt.subplots(2,2,figsize=(13,8))
for side in ('left','right'):
 q=read(P/('quiet_'+side+'.wav'));x=read(P/('host440_50_'+side+'.wav'));b=read(P/('board_probe_'+side+'.wav'))
 fq,pq=welch(q[FS:],FS,nperseg=FS);_,px=welch(x[FS:],FS,nperseg=FS)
 axs[0,0].plot(fq,10*np.log10(pq+1e-30),label=side+' quiet');axs[0,0].plot(fq,10*np.log10(px+1e-30),label=side+' host tone')
 axs[0,1].plot(np.arange(len(b))[::12]/FS,b[::12],label=side,alpha=.7)
 peak_index=np.argmax(abs(q));a['channels'][side]={'quiet_peak_time_seconds':float(peak_index/FS),'quiet_peak':float(max(abs(q))),'host_440_tone_over_quiet_db':lev['snr_50'][side],'raw_peak_all_measured':max(v[side]['peak'] for v in lev['captures'].values()),'selected_input_gain':lev['selected_input_gains'][side],'board_probe_band_over_quiet_db':float(20*np.log10(lev['captures']['board_probe'][side]['band']/lev['captures']['quiet'][side]['band']))}
axs[1,0].plot(np.arange(750)/FS*1000,h,label='error');axs[1,0].plot(np.arange(750)/FS*1000,hr,label='error repeat',alpha=.7)
for name,v in [('error',h),('error repeat',hr),('reference feedback',hf)]:axs[1,1].plot(f,20*np.log10(abs(np.fft.rfft(v,16384))+1e-20),label=name)
axs[0,0].set(xlim=(20,3500),xlabel='Hz',ylabel='PSD dB FS²/Hz',title='Host 440 Hz detection at 50% volume')
axs[0,1].set(xlabel='Seconds',ylabel='Raw ADC FS',title='Bounded ANC-speaker chirp, peak DAC 1/512 FS')
axs[1,0].set(xlabel='Tap delay (ms)',ylabel='Q23 coefficient / 2²³',title='Fresh error-path repeatability')
axs[1,1].set(xlim=(180,3400),xlabel='Hz',ylabel='Identified model magnitude (dB)',title='Models include identification/output and input gains')
for ax in axs.flat:ax.legend();ax.grid(alpha=.3)
fig.tight_layout();fig.savefig(P/'calibration.png',dpi=150)
(P/'analysis.json').write_text(json.dumps(a,indent=2)+'\n');print(json.dumps(a,indent=2))
