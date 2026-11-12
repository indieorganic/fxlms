"""Command-to-raw-microphone FIR; preserve recorded sample indices throughout."""
from pathlib import Path
import json
import numpy as np
from scipy.io import wavfile,savemat
from scipy import signal,linalg
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
P=Path(__file__).resolve().parent;fs=24000;L=1024
labels=['delay_error','delay_error_repeat','delay_error_half','delay_reference','delay_reference_repeat']
def read(label):
 a,u=wavfile.read(P/(label+'_left.wav'));b,y=wavfile.read(P/(label+'_right.wav'));assert a==b==fs
 return u.astype(float)/2**31,y.astype(float)/2**31
def fit(u,y):
 u=u-np.mean(u);y=y-np.mean(y);n=len(u)
 rr=signal.correlate(u,u,method='fft')[n-1:n+L-1]/n
 ry=signal.correlate(y,u,method='fft')[n-1:n+L-1]/n
 rr[0]*=1.00001
 return linalg.solve_toeplitz(rr,ry)
def score(u,y,h):
 z=signal.lfilter(h,[1],u);i=slice(5*fs,22*fs);e=y[i]-z[i];e-=e.mean();yy=y[i]-y[i].mean()
 sos=signal.butter(4,[180,1000],fs=fs,btype='bandpass',output='sos');yb=signal.sosfiltfilt(sos,yy);eb=signal.sosfiltfilt(sos,e)
 return {'prediction_snr_db':float(10*np.log10(np.var(yy)/np.var(e))),'r2':float(1-np.var(e)/np.var(yy)),'band180_1000_prediction_snr_db':float(10*np.log10(np.var(yb)/np.var(eb)))}
H={};report={'sample_rate_nominal':fs,'fir_taps':L,'delay_origin':'DAC input accepted at RX frame boundary; paired raw ADC frame completed at same boundary; no correlation realignment','models':{}}
fig,ax=plt.subplots(2,1,figsize=(11,8))
for label in labels:
 u,y=read(label);h=fit(u[5*fs:19*fs],y[5*fs:19*fs]);H[label]=h
 peak=int(np.argmax(abs(h)));energy=np.cumsum(h*h)/np.sum(h*h);onset=int(np.searchsorted(energy,.01));median=int(np.searchsorted(energy,.5))
 report['models'][label]={'peak_samples':peak,'peak_ms':peak/fs*1000,'energy_1pct_samples':onset,'energy_50pct_samples':median,'same_record_fit':score(u,y,h)}
 ax[0 if 'reference' not in label else 1].plot(np.arange(L)/fs*1000,h,label=label)
for a in ax:a.set_xlim(0,15);a.grid();a.legend();a.set_xlabel('Delay from accepted DAC command (ms nominal)');a.set_ylabel('Raw mic / DAC impulse gain')
fig.tight_layout();fig.savefig(P/'measured_delay.png');plt.close(fig)
report['independent_validation']={}
for train,test in [('delay_error','delay_error_repeat'),('delay_error','delay_error_half'),('delay_reference','delay_reference_repeat')]:
 u,y=read(test);h=H[train];ha=H[test];report['independent_validation'][test]={'training':train,**score(u,y,h),'fir_relative_l2_difference':float(np.linalg.norm(h-ha)/np.linalg.norm(h))}
# Compare previous ID taps without removing the measured command offset.
C=P.parent/'2026-11-11_replaced_setup_path_calibration'
v=np.array([int(s,16) for s in (C/'error_repeat_shat.hex').read_text().split()]);v=np.where(v>=2**23,v-2**24,v)/2**23/(.015625*.5)
h=H['delay_error'];cc=signal.correlate(h,v,mode='full');lag=int(signal.correlation_lags(len(h),len(v))[np.argmax(abs(cc))]);report['old_shat_comparison']={'best_shape_lag_samples':lag,'old_peak_samples':int(np.argmax(abs(v))),'measured_peak_samples':int(np.argmax(abs(h))),'note':'Lag comparison is diagnostic only; measured model is never shifted.'}
(P/'delay_report.json').write_text(json.dumps(report,indent=2)+'\n');savemat(P/'measured_paths.mat',{**H,'fs':fs,'old_error_raw':v});np.savetxt(P/'measured_error_fir.csv',H['delay_error'],delimiter=',');print(json.dumps(report,indent=2))
