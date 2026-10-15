"""Signal-scale diagnostic on pre-guard raw samples; not bit-exact controller replay."""
from pathlib import Path
import numpy as np,json
from scipy.io import wavfile
from scipy.signal import fftconvolve
P=Path(__file__).resolve().parent;old=P.parent/'2026-10-15_engine_objective1'
m=dict(l.split('=',1) for l in (old/'acoustic/objective1_r1_markers.txt').read_text().splitlines());a=int(m['anc_first_frame']);n=7200
sig=[]
for side in ('left','right'):
 fs,v=wavfile.read(old/f'acoustic/objective1_r1_{side}.wav');assert fs==24000
 sig.append(v[a:a+n].astype(float)/2**31*.5)
h=np.array([int(l,16) for l in (old/'calibration/error_shat.hex').read_text().splitlines()]);h=np.where(h>=2**23,h-2**24,h)/2**23*.5
fx=fftconvolve(sig[0],h)[:n];err=sig[1]
def process(x,obj):
 if obj==0:return np.diff(x,prepend=0)
 dc=lp=0.;out=[]
 for v in x:
  hp=v-dc;dc+=hp/256;lp+=(hp-lp)/4;out.append(lp)
 return np.asarray(out)
res={}
for o in (0,1):
 x=process(fx,o);e=process(err,o)
 res[str(o)]=dict(filtered_reference_update_rms=float(np.sqrt(np.mean(x*x))),error_update_rms=float(np.sqrt(np.mean(e*e))),zero_lag_gradient_proxy_rms=float(np.sqrt(np.mean((x*e)**2))))
r=dict(window='First 0.3 seconds after ANC marker, before external guard at approximately 0.439 seconds',method='Same recorded inputs and effective measured path, floating-point update-filter comparison; normalization, quantization, full tap gradients, output and feedback evolution are not modeled. This is not a stability prediction or bit-exact replay.',objectives=res,objective1_to_0_gradient_proxy_ratio=res['1']['zero_lag_gradient_proxy_rms']/res['0']['zero_lag_gradient_proxy_rms'])
(P/'update_scale.json').write_text(json.dumps(r,indent=2)+'\n');print(json.dumps(r,indent=2))
