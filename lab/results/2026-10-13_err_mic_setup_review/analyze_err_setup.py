import wave,json
from pathlib import Path
import numpy as np
from scipy import signal
r=Path('/data/fxlms/lab/results')
pairs=[
('host_440',r/'2026-10-13_204336_kria226_440hz_host_mics','ref_mic.wav','err_mic.wav',(5,25)),
('id_25',r/'2026-10-13_125044_kria226_path_identification_25pct','id_1_left.wav','id_1_right.wav',(3,23)),
('id_adjusted',r/'2026-10-13_130219_kria226_path_identification_25pct_volume_adjusted','id_1_left.wav','id_1_right.wav',(3,23)),
]
def read(p):
 with wave.open(str(p)) as w:
  n=w.getnframes(); fs=w.getframerate(); nch=w.getnchannels(); sw=w.getsampwidth(); raw=w.readframes(n)
 assert nch==1 and sw==3
 a=np.frombuffer(raw,dtype=np.uint8).reshape(-1,3).astype(np.int32)
 v=a[:,0]|(a[:,1]<<8)|(a[:,2]<<16);v=(v^0x800000)-0x800000
 return v.astype(np.float64)/8388608,fs
out={}
for name,d,lf,rf,(t0,t1) in pairs:
 x,fs=read(d/lf);y,f2=read(d/rf);assert fs==f2
 x=x[fs*t0:fs*t1];y=y[fs*t0:fs*t1]
 x-=x.mean();y-=y.mean()
 rmsx=np.sqrt(np.mean(x*x));rmsy=np.sqrt(np.mean(y*y))
 slope=np.dot(x,y)/np.dot(x,x)
 resid=y-slope*x
 # Channel transfer/coherence estimates, 200-1000 Hz, using synchronized mic ADCs.
 f,p=signal.welch(x,fs,nperseg=24000)
 _,py=signal.welch(y,fs,nperseg=24000)
 _,pxy=signal.csd(x,y,fs,nperseg=24000)
 mask=(f>=200)&(f<=1000)&(p>1e-12)
 coh=(abs(pxy[mask])**2/(p[mask]*py[mask]))
 out[name]=dict(fs=fs,seconds=t1-t0,ref_rms=float(rmsx),err_rms=float(rmsy),ref_err_rms_ratio=float(rmsx/rmsy),zero_lag_corr=float(np.corrcoef(x,y)[0,1]),err_from_ref_slope=float(slope),residual_rms_fraction_of_err=float(np.sqrt(np.mean(resid*resid))/rmsy),median_magnitude_squared_coherence_200_1000=float(np.median(coh)),coherence_bins=int(mask.sum()))
ids=[r/'2026-10-13_125044_kria226_path_identification_25pct/id_1_shat.hex',r/'2026-10-13_130219_kria226_path_identification_25pct_volume_adjusted/id_1_shat.hex']
def hex24(p):
 v=np.array([int(s.strip(),16) for s in p.read_text().splitlines()],dtype=np.int64)
 return np.where(v>=1<<23,v-(1<<24),v).astype(np.float64)/8388608
a,b=[hex24(p) for p in ids]
out['shat_comparison']=dict(taps=len(a),tap_corr=float(np.corrcoef(a,b)[0,1]),relative_l2_difference=float(np.linalg.norm(a-b)/np.linalg.norm(a)),norm_ratio_adjusted_over_first=float(np.linalg.norm(b)/np.linalg.norm(a)))
for hz in (200,300,440,500,600,700,800,900,1000):
 z=np.exp(-2j*np.pi*hz*np.arange(len(a))/24000)
 aa=np.dot(a,z);bb=np.dot(b,z)
 out['shat_comparison'][str(hz)+'hz']=dict(first_mag=float(abs(aa)),adjusted_mag=float(abs(bb)),adjusted_over_first_db=float(20*np.log10(abs(bb)/abs(aa))),phase_difference_deg=float(np.angle(bb/aa,deg=True)))
print(json.dumps(out,indent=2))
