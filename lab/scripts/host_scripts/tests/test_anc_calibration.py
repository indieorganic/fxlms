import sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import anc_calibration as a
import numpy as np
c=dict(id_gain=.25,id_err_gain=.5,ref_gain=.5,err_gain=.5,output_gain=.5,sample_rate=24000,sample_boundary='synthetic controller-output -> raw error; delay in SHAT',limiter_q23=65536,ramp_step=0,band_hz=[180,1000],core_peak_limit=.01,reference_peak_bound=.02,out_of_band_gain_limit=2.,feedback_uncertainty=2.,feedback_loop_bound=.5)
assert a.gains(c)==2
try:a.quantize([1-1/(4*a.Q)])
except ValueError:pass
else:raise AssertionError('rounded +1 wrapped')
assert a.quantize([-1])[0]==-a.Q
from scipy.signal import butter,sosfilt
rng=np.random.default_rng(10);x=sosfilt(butter(6,[250,800],btype="bandpass",fs=24000,output="sos"),rng.normal(0,.001,48000));d=.05*x
s=np.zeros(750);s[0]=.125 # g_id*g_e_id*Sphys: Sphys=1
q,r=a.fit(x,d,s,c,np.array([.01]),n=16)
v=a.predict(x,d,s,q,c)
assert v['model_reduction_db']>10 and not v['limiter_count'],v
c2=dict(c,output_gain=-.5);q2,r2=a.fit(x,d,s,c2,np.array([.01]),n=16)
assert np.max(abs(q+q2))<=1
assert a.predict(x,d,s,q2,c2)['model_reduction_db']>10
# Exact gain ramp: previous applied Q23 gain, including first zero sample.
c3=dict(c,output_gain=1/8,ramp_step=1)
q=np.zeros(750,dtype=np.int64);q[0]=a.Q//2
v=a.predict(np.r_[np.full(10,.5),np.zeros(23990)],np.zeros(24000),s,q,c3)
assert v['dac_peak_q23']==2,v
print('CALIBRATION_PASS',r)

# Raw -1 core times signed -1 gain saturates to positive maximum before limiter.
c4=dict(c,output_gain=-1.,limiter_q23=a.Q-1)
q=np.zeros(750,dtype=np.int64);q[:2]=a.Q-1
v=a.predict(np.full(24000,.75),np.zeros(24000),s,q,c4)
assert v['limiter_count']==0 and v['dac_peak_q23']<=a.Q-1
