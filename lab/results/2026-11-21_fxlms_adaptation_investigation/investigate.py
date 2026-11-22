"""Why FxLMS does not adapt on ANC3 (2026-11-21). Uses recorded mic WAVs from
../2026-11-21_anc3_random_noise/ and the RTL update arithmetic of
kr260_dma/fpga/rtl/anc_fxlms_24k_bram.sv (ANC_UPDATE):
  w[k] += sat24( (MU_ANC_Q23 * sat24((e*xf[k]) >>> 23)) >>> 23 ),  MU_ANC_Q23 = 280
>>> is an arithmetic (floor) shift. Input: x = ref ADC (Q23) * ref gain 1.0,
e = err ADC * 0.75 (Q16 49152, floor). xf = shat * x with per-term floor >>> 23
(approximated here by flooring the float convolution).
"""
import json
from pathlib import Path
import numpy as np
from scipy.io import wavfile
from scipy.signal import fftconvolve,coherence,welch
P=Path(__file__).resolve().parent;S=P.parent/'2026-11-21_anc3_random_noise';R=P.parents[2]
FS=24000;L=1050;MU=280;out={}
sh=np.array([int(w,16) for w in (S/'identify_b_shat.hex').read_text().split()]);sh=np.where(sh>=2**23,sh-2**24,sh)
def load(label):
 _,x=wavfile.read(S/(label+'_left.wav'));_,e=wavfile.read(S/(label+'_right.wav'))
 return x.astype(np.int64)>>8,((e.astype(np.int64)>>8)*49152)>>16
# 1. Update magnitude distribution (ANC-off and FxLMS -131072 captures)
for label in ('noise_r1_off0','noise_r1_fxlms'):
 x,e=load(label);xf=np.floor(fftconvolve(x.astype(float),sh.astype(float))[:len(x)]/2**23).astype(np.int64)
 n=slice(5*FS,26*FS);p=(e[n]*xf[n])>>23;u=(MU*p)>>23;vals,cnt=np.unique(u,return_counts=True)
 ideal=MU*(e[n].astype(float)*xf[n])/2**46
 out[label]={'x_rms_fs':float(x[n].std()/2**23),'e_rms_fs':float(e[n].std()/2**23),'xf_rms_fs':float(xf[n].std()/2**23),
  'p_median_abs':float(np.median(abs(p))),'p_999pct_abs':float(np.percentile(abs(p),99.9)),'dead_zone_threshold':2**23//MU,
  'update_value_fractions':{str(v):float(c/len(u)) for v,c in zip(vals,cnt)},
  'ideal_update_rms_lsb':float(ideal.std()),'ideal_update_mean_lsb':float(ideal.mean()),'actual_update_mean_lsb':float(u.mean()),
  'ideal_time_constant_hours':float(1/(2*MU/2**23*(xf[n].std()/2**23)**2)/FS/3600)}
# 2. Predicted drift output vs observed external-guard DAC peak (FxLMS -131072, r1)
x,e=load('noise_r1_fxlms');xf=np.floor(fftconvolve(x.astype(float),sh.astype(float))[:len(x)]/2**23).astype(np.int64)
m=dict(l.split('=',1) for l in (S/'noise_r1_fxlms_markers.txt').read_text().splitlines());a=int(m['anc_first_frame']);b=int(m['anc_last_frame'])
drift=[]
for T in (a+FS,a+6*FS,a+12*FS,b-FS):
 w=np.array([-np.count_nonzero((e[a:T]*xf[a-k:T-k])<0) for k in range(L)])
 y=np.array([np.sum((w*x[i-np.arange(L)])>>23) for i in range(T,T+FS//2,4)]);dac=y*-131072/2**23
 drift.append({'seconds_of_anc':(T-a)/FS,'mean_w_fs':float(w.mean()/2**23),'y_rms_fs':float(y.std()/2**23),'pred_dac_rms_q23':float(dac.std()),'pred_dac_peak_q23':float(abs(dac).max())})
out['drift_prediction']=drift;out['observed_guard_dac_peak_q23']=json.loads((S/'noise_r1_fxlms_guard.json').read_text())['max_dac_peak_q23']
# 3. Coherence bound and MATLAB design levels
for label in ('noise_r1_off0','noise_r2_off2'):
 x,e=load(label);x=x[5*FS:26*FS].astype(float);e=e[5*FS:26*FS].astype(float);f,C=coherence(x,e,FS,nperseg=4096);_,Pe=welch(e,FS,nperseg=4096);bnd=(f>=180)&(f<=1000)
 out.setdefault(label,{});out[label]['band_coherence_mean']=float(C[bnd].mean());out[label]['wiener_bound_db']=float(-10*np.log10(np.sum(Pe[bnd]*(1-C[bnd]))/np.sum(Pe[bnd])))
M=R/'matlab/matlab_out_bittrue_fixed_v2_24k';out['matlab_design_x_rms_fs']=float(np.loadtxt(M/'x_q23_int.txt').std()/2**23);out['matlab_design_d_rms_fs']=float(np.loadtxt(M/'d_q23_int.txt').std()/2**23)
(P/'results.json').write_text(json.dumps(out,indent=2)+'\n');print(json.dumps(out,indent=1))
