"""Generate RTL test vectors for tb_fxlms_nlms.sv from the bit-true model.
Inputs: recorded ANC-off random-noise mics (2026-11-21), x = ref ADC (gain 1.0),
e = err ADC * 0.75 (Q16 floor) -- the exact on-board input scaling. Open loop:
e is replayed, not fed back, which is sufficient for bit-exact datapath checks.
Each case file: first line "mode mu n", then n lines "x e y gain pwr".
"""
import sys,numpy as np
from pathlib import Path
from scipy.io import wavfile
P=Path(__file__).resolve().parent;sys.path.insert(0,str(P));from fxlms_model import FxLMS
S=P.parent/'2026-11-21_anc3_random_noise'
sh=np.array([int(w,16) for w in (S/'identify_b_shat.hex').read_text().split()]);sh=np.where(sh>=2**23,sh-2**24,sh)
(P/'vectors/shat.hex').write_text((S/'identify_b_shat.hex').read_text())
_,xr=wavfile.read(S/'noise_r1_off0_left.wav');_,er=wavfile.read(S/'noise_r1_off0_right.wav')
x=(xr.astype(np.int64)>>8)[5*24000:];e=(((er.astype(np.int64)>>8)*49152)>>16)[5*24000:]
def case(name,mode,mu,xs,es,model_mu):
    m=FxLMS(sh,mu_nlms=model_mu);lines=[f'{mode} {mu} {len(xs)}']
    for a,b in zip(xs,es):
        y=m.step(int(a),int(b));lines.append(f'{int(a)} {int(b)} {y} {m.gain if m.nlms else 0} {m.pwr if m.nlms else 0}')
    (P/'vectors'/(name+'.txt')).write_text('\n'.join(lines)+'\n')
    w=m.w;print(f'{name}: mode={mode} mu={mu} n={len(xs)} nonzero_y={sum(1 for l in lines[1:] if l.split()[2]!="0")} final_gain={m.gain} max|w|={int(abs(w).max())} sat_w={int(np.count_nonzero(abs(w)>=2**23-1))}')
z=np.zeros(300,np.int64)
case('a_mu001_quietlead',2,8389,np.r_[z,x[:2700]],np.r_[z,e[:2700]],8389)
case('b_mu01',2,83886,x[3000:6000],e[3000:6000],83886)
X=np.clip(x[6000:7500]*40,-2**23,2**23-1);E=np.clip(e[6000:7500]*40,-2**23,2**23-1)
case('c_stress_mu05',2,4194304,X,E,4194304)
case('d_mu0_legacy',2,0,x[8000:9500],e[8000:9500],0)
case('e_negmu_legacy',2,0x800123,x[9500:10500],e[9500:10500],0)
case('f_phase4_ignores_mu',1,83886,x[11000:12500],e[11000:12500],0)
case('g_gainclamp_maxmu',2,8388607,np.r_[z[:200],x[13000:13600]],np.r_[z[:200],e[13000:13600]],8388607)
