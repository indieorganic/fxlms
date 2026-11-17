from pathlib import Path
import json
import numpy as np
from scipy.io import loadmat,wavfile
from scipy.signal import welch,csd,fftconvolve
P=Path(__file__).resolve().parent;R=P.parents[2];fs=24000
D=loadmat(R/'lab/results/2026-11-12_reference_only_fir/design.mat',squeeze_me=True);W=D['c']/2**int(D['frac'])
paths=loadmat(R/'lab/results/2026-11-12_moved_reference_noise/measured_paths.mat',squeeze_me=True)
loops=[]
for name in ['delay_reference','delay_reference_repeat']:
 h=np.convolve(W,np.r_[0,paths[name]]);n=16384;mag=np.abs(np.fft.rfft(h,n));der=np.pi/n*np.sum(np.arange(len(h))*abs(h));dense=np.abs(np.fft.rfft(h,1048576));loops.append({'path':name,'fft_peak':float(mag.max()),'derivative_allowance':float(der),'bound':float(mag.max()+der),'dense_peak':float(dense.max()),'peak_frequency_hz':float(np.argmax(dense)*fs/1048576)})
rows=[]
for name in ['airplaneinterior','citynoise','citypark','factoryfan']:
 for rep in [1,2,3]:
  base=R/'lab/results/2026-11-12_reference_only_real_noise';stem=f'{name}_r{rep}_off'
  _,x=wavfile.read(base/(stem+'_left.wav'));_,d=wavfile.read(base/(stem+'_right.wav'));x=x[5*fs:26*fs].astype(float)/2**31;d=d[5*fs:26*fs].astype(float)/2**31
  args=dict(fs=fs,nperseg=8192,noverlap=4096);f,xx=welch(x,**args);_,dd=welch(d,**args);_,xd=csd(x,d,**args);coh=np.clip(abs(xd)**2/np.maximum(xx*dd,1e-30),0,1)
  row={'name':f'{name}_r{rep}','bands':{}}
  for lo,hi in [(180,400),(400,700),(700,1000),(180,1000),(1000,5000)]:
   mask=(f>=lo)&(f<hi);v=float(np.sum(coh[mask]*dd[mask])/np.sum(dd[mask]));row['bands'][f'{lo}-{hi}']={'error_power_weighted_coherence':v,'noncausal_linear_ideal_db':float(-10*np.log10(max(1-v,1e-10)))}
  rows.append(row)
res={'scope':'Exploratory OFF-record spectral analysis; coherence is finite-record/noncausal and does not establish achievable causal ANC attenuation. Dense loop sampling is diagnostic, not a certified continuous-frequency bound.','feedback_bounds':loops,'off_record_coherence':rows}
(P/'review.json').write_text(json.dumps(res,indent=2)+'\n')
print(json.dumps(loops,indent=2))
for name in ['airplaneinterior','citynoise','citypark','factoryfan']:
 v=[z for z in rows if z['name'].startswith(name)]
 print(name,{k:round(float(np.median([z['bands'][k]['error_power_weighted_coherence'] for z in v])),3) for k in v[0]['bands']})
