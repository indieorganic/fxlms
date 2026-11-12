"""Align baseline to ANC run from reference-mic OFF windows only."""
from pathlib import Path
import json,sys
import numpy as np
from scipy import signal
from scipy.io import wavfile,savemat
P=Path(__file__).resolve().parent;ROOT=P.parents[2];sys.path.insert(0,str(ROOT/'lab/scripts/host_scripts'))
from decode_three_signal import decode
name=sys.argv[1];fs=24000;out=P/(name+'_analysis');out.mkdir(exist_ok=True)
r=decode(P/(name+'_on_trace.bin'),P/(name+'_on_markers.txt'),out)
def wave(state,side):
 f,x=wavfile.read(P/(name+'_'+state+'_'+side+'.wav'));assert f==fs;return x.astype(float)/2**31
xo,do=wave('off','left'),wave('off','right');xn,dn=wave('on','left'),wave('on','right');u=wave('on','dac');N=len(xn)
sos=signal.butter(4,[100,3000],btype='bandpass',fs=fs,output='sos');a=signal.sosfiltfilt(sos,xo);b=signal.sosfiltfilt(sos,xn)
def lag_at(start,end,center=0,radius=.4):
 i=int(start*fs);j=int(end*fs);lo=int(center-radius*fs);hi=int(center+radius*fs)
 off=a[i+lo:j+hi];on=b[i:j];cc=signal.correlate(off,on,mode='valid',method='fft');k=int(np.argmax(cc));frac=0
 if 0<k<len(cc)-1:frac=.5*(cc[k-1]-cc[k+1])/(cc[k-1]-2*cc[k]+cc[k+1])
 lag=lo+k+frac;aligned=np.interp(np.arange(i,j)+lag,np.arange(len(a)),a);corr=float(np.corrcoef(aligned,on)[0,1]);return lag,corr
l0,c0=lag_at(.8,2.7);l1,c1=lag_at(27.3,29.2,l0,.05)
cent0=(.8+2.7)/2*fs;cent1=(27.3+29.2)/2*fs;idx=np.arange(N);lags=l0+(idx-cent0)*(l1-l0)/(cent1-cent0);q=idx+lags
usable=bool(min(c0,c1)>.7 and abs((l1-l0)/(cent1-cent0)*1e6)<100)
if not usable:q=idx.copy()  # Reject unreliable timing estimate; preserve baseline for standalone simulation.
x0=np.interp(q,idx,xo);d0=np.interp(q,idx,do)
# Sequence-derived raw frame indices; each completion represents previous ADC frame.
fr=np.loadtxt(out/'transaction_frames.txt',dtype=np.int64);first=int(fr[0,1])-1;count=len(fr);assert np.array_equal(fr[:,1],np.arange(fr[0,1],fr[0,1]+count))
assert first>=0 and first+count<=N
assert r['raw_pair_match_count_by_frame_offset']['-1']==count
sl=slice(first,first+count)
savemat(out/'inputs.mat',{'x0':x0[sl],'d0':d0[sl],'x_hw':xn[sl],'e_hw':dn[sl],'u_hw':u[sl],'fs':fs,'first_raw_frame':first,'alignment_lags':np.array([l0,l1]),'reference_off_correlation':np.array([c0,c1])})
al={'reference_only_alignment':True,'pre_lag_samples':l0,'post_lag_samples':l1,'relative_drift_ppm':(l1-l0)/(cent1-cent0)*1e6,'pre_reference_correlation':c0,'post_reference_correlation':c1,'usable':usable,'alignment_applied':usable,'interpolation':'linear; frequency and phase uncertainty remains, especially where reference SNR is low','first_raw_frame':first,'transactions':count}
(out/'alignment.json').write_text(json.dumps(al,indent=2)+'\n');print(json.dumps(al,indent=2))
