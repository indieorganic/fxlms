"""Empirical causal prediction and plant-aware fixed-FIR feasibility, held-out seed."""
from pathlib import Path
import json
import numpy as np
from scipy import signal,linalg
from scipy.io import wavfile,loadmat,savemat
P=Path(__file__).resolve().parent;fs=24000;L=1050
M=loadmat(P.parent/'2026-11-11_secondary_delay_validation/measured_paths.mat');S=M['delay_error'].ravel();S=np.r_[0,S] # controller calculation -> accepted DAC, plus measured electroacoustic path

def pair(name):
 out=[]
 for side in ('left','right'):
  f,x=wavfile.read(P/(name+'_off_'+side+'.wav'));assert f==fs;v=x[4*fs:28*fs].astype(float)/2**31;out.append(v-v.mean())
 return out
x,d=pair('train');xv,dv=pair('validation');N=18*fs

def corr(a,b,l0,count):
 n=len(a);return signal.correlate(a,b,method='fft')[n-1+l0:n-1+l0+count]/n

def fit(v,target,lag,ridge):
 r=corr(v,v,0,L);c=corr(target,v,lag,L);r[0]*=1+ridge;return linalg.solve_toeplitz(r,c)

def shift(a,lag):
 if lag>0:return np.r_[np.zeros(lag),a[:-lag]]
 if lag<0:return np.r_[a[-lag:],np.zeros(-lag)]
 return a

def score(d,e):
 i=slice(2*fs,None);sos=signal.butter(3,[180,1000],btype='bandpass',fs=fs,output='sos');db=signal.sosfiltfilt(sos,d);eb=signal.sosfiltfilt(sos,e)
 return {'overall_db':float(10*np.log10(np.var(d[i])/np.var(e[i]))),'band180_1000_db':float(10*np.log10(np.var(db[i])/np.var(eb[i])))}
# Regularization is selected on the training recording only.
rows=[]
for lag in (-48,-24,0,12,24,25,36,48,96):
 candidates=[]
 for ridge in (.0001,.001,.01,.1):
  h=fit(x[:N],d[:N],lag,ridge);z=shift(signal.lfilter(h,[1],x),lag);mse=np.mean((d[N+L:]-z[N+L:])**2);candidates.append((mse,h,ridge))
 _,h,ridge=min(candidates,key=lambda t:t[0]);pred=shift(signal.lfilter(h,[1],xv),lag);rows.append({'reference_delay_samples':lag,'ridge':ridge,'validation_prediction_reduction':score(dv,dv-pred),'note':'negative delay allows future reference and is noncausal'})
cc=signal.correlate(d,x,method='fft');lags=signal.correlation_lags(len(d),len(x));keep=abs(lags)<=240;peak=int(lags[keep][np.argmax(abs(cc[keep]))]);peakcorr=float(cc[keep][np.argmax(abs(cc[keep]))]/np.sqrt(sum(x*x)*sum(d*d)))
f,pd=signal.welch(dv,fs,nperseg=8192);_,coh=signal.coherence(xv,dv,fs,nperseg=8192)
coherence={}
for lo,hi in ((100,5000),(180,1000)):
 b=(f>=lo)&(f<=hi);coherence[f'{lo}_{hi}']={'error_power_weighted_coherence':float(sum(pd[b]*coh[b])/sum(pd[b])),'optimistic_noncausal_linear_reduction_db':float(10*np.log10(sum(pd[b])/sum(pd[b]*(1-coh[b]))))}
# Full secondary path included in regression. This is a candidate linear
# controller, not a certified optimum; exclude feedback and test output bounds.
q=signal.lfilter(S,[1],x);candidates=[]
for ridge in (.0001,.001,.01,.1,1):
 w=fit(q[:N],-d[:N],0,ridge);u=signal.lfilter(w,[1],x);e=d+signal.lfilter(S,[1],u);candidates.append((np.mean(e[N+L:]**2),w,ridge))
_,w,ridge=min(candidates,key=lambda t:t[0]);u=signal.lfilter(w,[1],xv);e=dv+signal.lfilter(S,[1],u);uc=np.clip(u,-58981/2**23,58981/2**23);ec=dv+signal.lfilter(S,[1],uc)
plant={'ridge':ridge,'linear_validation':score(dv,e),'bounded_validation':score(dv,ec),'unconstrained_peak_dac':float(max(abs(u))),'limited_fraction':float(np.mean(u!=uc)),'assumptions':'fixed1050-tap causal FIR, measured secondary path plus one-frame schedule, no speaker-to-reference feedback; fitted on training only; model feasibility estimate, not guaranteed acoustic bound'}
r={'sample_rate':fs,'cross_correlation_peak_lag_samples':peak,'peak_normalized_correlation':peakcorr,'secondary_impulse_peak_plus_schedule_samples':int(np.argmax(abs(S))),'lag_interpretation':'positive peak means error follows reference; correlation peak is not a pure propagation delay or causality proof','prediction_taps':L,'held_out_prediction':rows,'coherence':coherence,'plant_aware_controller':plant}
(P/'causality.json').write_text(json.dumps(r,indent=2)+'\n');savemat(P/'causal_controller.mat',{'w':w,'S':S,'fs':fs});print(json.dumps(r,indent=2))
