"""Closed-loop prediction with the bit-true model on recorded signals.
x = recorded reference, d = recorded ANC-off error (err gain 0.75 applied),
physical controller->error path = (live gain / ID gain) * SHAT = -SHAT for
live gain -131072 (SHAT identified at +131072 includes the 0.75 error gain).
e[n] = sat24(d[n] + sum_k sat24(-shat[k]*y[n-k] >> 23)). The real path differs
from SHAT (two IDs differed 3.8% L2), so this is a prediction, not acceptance.
Usage: closed_loop_sim.py MU_Q23 [seconds]
"""
import sys,json,numpy as np
from pathlib import Path
from scipy.io import wavfile
from scipy.signal import butter,sosfiltfilt
P=Path(__file__).resolve().parent;sys.path.insert(0,str(P));from fxlms_model import FxLMS,sat
S=P.parent/'2026-11-21_anc3_random_noise'
mu=int(sys.argv[1]);secs=float(sys.argv[2]) if len(sys.argv)>2 else 24;FS=24000
sh=np.array([int(w,16) for w in (S/'identify_b_shat.hex').read_text().split()]);sh=np.where(sh>=2**23,sh-2**24,sh).astype(np.int64)
_,xr=wavfile.read(S/'noise_r1_off0_left.wav');_,er=wavfile.read(S/'noise_r1_off0_right.wav')
x=(xr.astype(np.int64)>>8)[3*FS:];d=(((er.astype(np.int64)>>8)*49152)>>16)[3*FS:];N=int(secs*FS)
m=FxLMS(sh,mu_nlms=mu);plant=-sh;yh=np.zeros(750,np.int64);es=np.zeros(N,np.int64);ys=np.zeros(N,np.int64)
for n in range(N):
    # Hardware order: x(n),e(n) from one ADC frame; y(n) computed; update with e(n).
    # y(n) reaches e(n) only through shat[0] (~0: simultaneous capture).
    y=m.forward(int(x[n]));yh=np.roll(yh,1);yh[0]=y
    e=int(sat(d[n]+np.sum(sat((plant*yh)>>23))));m.update(e);es[n]=e;ys[n]=y
sos=butter(4,[180,1000],btype='bandpass',fs=FS,output='sos');bd=sosfiltfilt(sos,d[:N].astype(float));be=sosfiltfilt(sos,es.astype(float))
out={'mu_q23':mu,'mu':mu/2**23,'seconds':secs}
for a,b in [(0,2),(2,6),(6,12),(12,secs)]:
    sl=slice(int(a*FS),int(b*FS));out[f'band_reduction_db_{a}_{b}s']=float(20*np.log10(bd[sl].std()/be[sl].std()))
out['final_gain_q19']=int(m.gain);out['max_abs_w']=int(abs(m.w).max());out['y_peak_fs']=float(abs(ys).max()/2**23);out['dac_peak_q23_at_131072']=float(abs(ys).max()/64)
(P/f'closed_loop_mu{mu}.json').write_text(json.dumps(out,indent=2)+'\n');print(json.dumps(out))
