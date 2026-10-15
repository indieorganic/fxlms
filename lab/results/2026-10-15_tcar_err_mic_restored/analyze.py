"""Levels, quiet/noise comparison and source/mic transfer estimates.
Clock alignment uses 180–1000 Hz broadband energy. No claim of absolute
acoustic flight time: playback and board capture do not share a trigger/clock.
"""
import os
os.environ.setdefault('MPLCONFIGDIR','/tmp/mic-check-mpl')
from pathlib import Path
import json
import numpy as np
from scipy.io import wavfile
from scipy.signal import welch,csd,coherence,correlate,correlation_lags,butter,sosfiltfilt,iirnotch,filtfilt
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
P=Path(__file__).resolve().parent;FS=24000

def read(name):
 fs,v=wavfile.read(P/name);assert fs==FS
 return v.astype(float)/2**(v.dtype.itemsize*8-1)
def db(v):return float(20*np.log10(max(v,1e-20)))
def psd(x):return welch(x,FS,nperseg=FS)
def broadband(x):
 y=sosfiltfilt(butter(4,[180,1000],fs=FS,btype='bandpass',output='sos'),x)
 for hz in ():
  b,a=iirnotch(hz,15,fs=FS);y=filtfilt(b,a,y)
 return y

def levels(x):
 f,p=psd(x);mask=(f>=180)&(f<=1000);nt=mask.copy()
 for hz in ():nt&=abs(f-hz)>5
 out=dict(dc=float(np.mean(x)),rms=float(np.std(x)),rms_dbfs=db(np.std(x)),peak=float(abs(x).max()),peak_dbfs=db(abs(x).max()),headroom_db=-db(abs(x).max()),clipped_samples=int((abs(x)>=.9999).sum()))
 for name,m in [('band',mask),('test_band',nt),('hum60',abs(f-60)<=2),('hum50',abs(f-50)<=2),('high',f>=4000)]+[(str(h)+'hz',abs(f-h)<=5) for h in (300,440,600)]:out[name+'_rms']=float(np.sqrt(p[m].sum()))
 out['strongest_bins_hz']=[float(f[k]) for k in np.argsort(p)[-8:][::-1]]
 return out

def offset(source,record):
 c=correlate(source,record,mode='valid',method='fft');k=int(np.argmax(abs(c)));v=abs(c);frac=0.
 if 0<k<len(c)-1:frac=.5*(v[k-1]-v[k+1])/(v[k-1]-2*v[k]+v[k+1])
 return k+frac

def align(source,record):
 sx=broadband(source);ry=broadband(record);n=len(record);points=[]
 for i in range(FS,n-2*FS+1,2*FS):
  k=offset(sx,ry[i:i+2*FS]);points.append((i+FS,k-i))
 centers,offsets=np.array(points).T;coef=np.polyfit(centers,offsets,1)
 positions=coef[1]+(1+coef[0])*np.arange(n);assert positions.min()>=0 and positions.max()<len(source)-1
 x=np.interp(positions,np.arange(len(source)),source)
 return x,dict(source_offset_samples=float(coef[1]),relative_clock_slope_ppm=float(coef[0]*1e6),offset_residual_samples=(offsets-np.polyval(coef,centers)).tolist(),chunk_offsets=points,broadband_correlation=float(np.corrcoef(broadband(x)[FS:-FS],ry[FS:-FS])[0,1]))

def transfer(x,y):
 f,p=welch(x,FS,nperseg=4096);_,p2=welch(y,FS,nperseg=4096);_,c=csd(x,y,FS,nperseg=4096);h=c/np.maximum(p,1e-30);coh=abs(c)**2/np.maximum(p*p2,1e-30);m=(f>=180)&(f<=1000)
 for hz in ():m&=abs(f-hz)>12
 bands={}
 for lo,hi in ((180,300),(300,500),(500,750),(750,1000)):
  b=m&(f>=lo)&(f<hi);bands[f'{lo}-{hi}']=dict(median_coherence=float(np.median(coh[b])),median_transfer_db=float(np.median(20*np.log10(abs(h[b])+1e-20))))
 return dict(test_band_median_coherence=float(np.median(coh[m])),bands=bands,tones={str(hz):dict(gain_db=db(abs(h[np.argmin(abs(f-hz))])),phase_deg=float(np.angle(h[np.argmin(abs(f-hz))],deg=True)),coherence=float(coh[np.argmin(abs(f-hz))])) for hz in (300,440,600)}),(f,h,coh)

source=read('source.wav');assert source.ndim==1
report=dict(source=levels(source),quiet={},runs={},note='Raw ADC channels; input gain registers do not rescale these recordings. Source transfer includes host volume, speaker, room and microphone. Absolute source alignment includes unsynchronized start offset; only relative microphone delay is directly comparable.')
quiet={side:read('quiet_'+side+'.wav') for side in ('left','right')}
for side,v in quiet.items():report['quiet'][side]=levels(v)
fig,axs=plt.subplots(3,2,figsize=(13,12));f,p=psd(source);axs[0,0].plot(f,10*np.log10(p+1e-20),label='Source WAV')
for label in ('noise1','noise2'):
 vals={side:read(label+'_'+side+'.wav') for side in ('left','right')};r={}
 for side,v in vals.items():
  lev=levels(v);q=report['quiet'][side]
  lev['noise_over_quiet_db']={band:db(lev[band+'_rms']/max(q[band+'_rms'],1e-20)) for band in ('band','test_band','hum60')}
  if side=='left':
   x,al=align(source,v);shared_x=x.copy();shared_alignment=al.copy()
  else:
   x=shared_x;al=dict(shared_alignment,method='same source timing as reference; both microphones share ADC clock')
  tr,(f,h,coh)=transfer(x[FS:-FS],v[FS:-FS])
  al['valid']=bool(abs(al['relative_clock_slope_ppm'])<1000 and max(abs(z) for z in al['offset_residual_samples'])<24 and abs(al['broadband_correlation'])>.1)
  if not al['valid']:
   tr=dict(valid=False,reason='Source alignment failed: insufficient source correlation or inconsistent chunk offsets; no source coherence/phase estimate accepted');h[:]=np.nan;coh[:]=np.nan
  else:tr['valid']=True
  r[side]=dict(levels=lev,alignment=al,source_transfer=tr)
  if label=='noise1':
   fr,pr=psd(v);_,pq=psd(quiet[side]);axs[0,0].plot(fr,10*np.log10(pr+1e-20),label=side);axs[0,1].plot(fr,10*np.log10(pq+1e-20),label=side+' quiet');axs[1,0].plot(f,20*np.log10(abs(h)+1e-20),label=side);axs[1,1].plot(f,coh,label=side);axs[2,0].plot(np.arange(2400)/FS,v[FS:FS+2400],label=side)
 tr,(f,h,coh)=transfer(vals['left'],vals['right']);r['mic_transfer']=tr
 l=broadband(vals['left']);e=broadband(vals['right']);cc=correlate(e,l,method='fft');lags=correlation_lags(len(e),len(l));m=abs(lags)<=FS//10;k=np.argmax(abs(cc[m]));lag=int(lags[m][k]);r['err_delay_relative_ref_ms']=1000*lag/FS;r['err_minus_ref_rms_db']=db(np.std(vals['right'])/np.std(vals['left']));r['err_minus_ref_peak_db']=db(abs(vals['right']).max()/abs(vals['left']).max())
 if label=='noise1':axs[2,1].plot(f,coh,label='ref → err')
 report['runs'][label]=r
(P/'analysis.json').write_text(json.dumps(report,indent=2)+'\n')
for ax in (axs[0,0],axs[0,1]):ax.set_xlim(0,1500);ax.set_ylim(-110,-25);ax.set_ylabel('PSD (dB FS²/Hz)');ax.set_xlabel('Hz')
axs[0,0].set_title('Playback source and mic spectra (different digital scales)');axs[0,1].set_title('Quiet microphone spectra')
axs[1,0].set_ylim(-20,25);axs[1,0].set_title('Mic/source transfer (low-coherence bins uncertain)');axs[1,0].set_ylabel('dB ADC FS / source WAV FS');axs[1,1].set_title('Source/mic coherence (tones included)');axs[2,0].set_title('Raw mic waveforms, 100 ms');axs[2,0].set_xlabel('seconds');axs[2,0].set_ylabel('ADC full scale');axs[2,1].set_title('Reference/error coherence')
for ax in (axs[1,0],axs[1,1],axs[2,1]):ax.set_xlim(180,1000);ax.set_xlabel('Hz')
for ax in (axs[1,1],axs[2,1]):ax.set_ylim(0,1.05)
for ax in axs.flat:ax.grid(alpha=.3);ax.legend()
fig.tight_layout();fig.savefig(P/'mic_analysis.png',dpi=150)
for label,r in report['runs'].items():
 print(label,'err delay ms',r['err_delay_relative_ref_ms'],'RMS ratio dB',r['err_minus_ref_rms_db'])
 for side in ('left','right'):
  v=r[side];print(side,v['levels'],'align',v['alignment'],'transfer',v['source_transfer'])
 print('MIC TRANSFER',r['mic_transfer'])
