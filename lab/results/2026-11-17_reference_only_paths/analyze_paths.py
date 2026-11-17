"""Fit frame-aligned paths; average reference fits and validate on other runs."""
from pathlib import Path
import json
import numpy as np
from scipy.io import wavfile,savemat
from scipy.signal import correlate,lfilter,butter,sosfiltfilt
from scipy.linalg import solve_toeplitz
P=Path(__file__).resolve().parent;fs=24000;L=1024
measurements=json.loads((P/'measurements.json').read_text());H={};data={}
for label,record in measurements.items():
 m=record['markers'];assert m['capture_valid']=='1' and m['transport_valid']=='1' and m['live_faults']=='0'
 a,u=wavfile.read(P/(label+'_left.wav'));b,y=wavfile.read(P/(label+'_right.wav'));assert a==b==fs
 u=u.astype(float)/2**31;y=y.astype(float)/2**31;data[label]=(u,y)
 sl=slice(5*fs,25*fs);uu=u[sl]-np.mean(u[sl]);yy=y[sl]-np.mean(y[sl]);n=len(uu)
 rr=correlate(uu,uu,method='fft')[n-1:n+L-1]/n;ry=correlate(yy,uu,method='fft')[n-1:n+L-1]/n;rr[0]*=1.00001
 H[label]=solve_toeplitz(rr,ry)
H['reference_average']=(H['delay_reference']+H['delay_reference_repeat'])/2
sos=butter(4,[180,1000],fs=fs,btype='bandpass',output='sos')
def score(label,h):
 u,y=data[label];pred=lfilter(h,[1],u);sl=slice(5*fs,25*fs);d=y[sl]-np.mean(y[sl]);e=y[sl]-pred[sl];e-=np.mean(e);db=sosfiltfilt(sos,d);eb=sosfiltfilt(sos,e)
 return {'r2':float(1-np.var(e)/np.var(d)),'band_prediction_snr_db':float(10*np.log10(np.var(db)/np.var(eb))),'fir_relative_difference':float(np.linalg.norm(H[label]-h)/np.linalg.norm(h))}
validation={label:score(label,H['reference_average']) for label in ('delay_reference_third','delay_reference_fourth')}
adequate=all(v['r2']>=.2 and v['band_prediction_snr_db']>=3 and v['fir_relative_difference']<=.5 for v in validation.values())
r={'fit_seconds_per_run':20,'average_reference_runs':['delay_reference','delay_reference_repeat'],'independent_reference_validation':validation,'secondary_repeat_validation':score('delay_error_repeat',H['delay_error']),'secondary_peak_samples':int(np.argmax(abs(H['delay_error']))),'feedback_measurement_adequate':adequate,'quality_gate':{'minimum_r2':.2,'minimum_band_prediction_snr_db':3,'maximum_fir_relative_difference':.5},'scope':'Fresh synchronized path evidence; averaging does not remove systematic probe/background correlation. These thresholds gate model confidence, not guaranteed physical stability.'}
(P/'averaging_report.json').write_text(json.dumps(r,indent=2)+'\n');savemat(P/'measured_paths.mat',{**H,'fs':fs});print(json.dumps(r,indent=2))
