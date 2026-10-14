"""FXE3 typed calibration, conservative causal fitting and Q23 prediction.

Run with /usr/bin/python3. Requires numpy/scipy. Calibration JSON declares
sample boundaries, signed DAC gain, reference/error gains and measured feedback.
The fitter solves a causal constrained ridge problem with ADMM, then scales
conservatively to satisfy frequency/output/feedback bounds. It does not claim
that the final scaled solution is the globally optimal constrained controller.
"""
import argparse
import hashlib
import json
from pathlib import Path
import numpy as np
from scipy.io import wavfile
from scipy.signal import welch, csd, lfilter
from scipy.linalg import cho_factor, cho_solve

Q = 1 << 23
FS = 24000

def read_hex(path):
    words = [int(s, 16) for s in Path(path).read_text().splitlines()]
    if len(words) != 750 or any(v < 0 or v >= 1 << 24 for v in words):
        raise ValueError('Expected exactly 750 unsigned 24-bit hex words')
    return np.array([(v ^ Q)-Q for v in words], dtype=np.int64)

def quantize(h):
    h = np.asarray(h)
    if not np.isfinite(h).all(): raise ValueError('Nonfinite coefficient')
    # MATLAB-compatible rounding away from zero; validate AFTER rounding.
    q = np.sign(h)*np.floor(np.abs(h)*Q+.5)
    if np.any(q < -Q) or np.any(q > Q-1): raise ValueError('Rounded Q23 coefficient out of range')
    return q.astype(np.int64)

def fnv(q):
    v = 2166136261
    for x in q:
        for shift in (0, 8, 16): v = ((v ^ ((int(x) >> shift) & 255))*16777619) & 0xffffffff
    return v

def gains(c):
    for key in ('id_gain','id_err_gain','ref_gain','err_gain','output_gain'):
        if not np.isfinite(c[key]): raise ValueError('Nonfinite '+key)
    if not -1 <= c['id_gain'] < 1 or c['id_gain']==0: raise ValueError('Invalid ID gain')
    if not 0 < c['id_err_gain'] <= 16: raise ValueError('Invalid ID error gain')
    if not 0 < c['ref_gain'] <= 16 or not 0 < c['err_gain'] <= 16: raise ValueError('Invalid mic gains')
    if not -1 <= c['output_gain'] < 1 or c['output_gain']==0: raise ValueError('Invalid live output gain')
    for key in ('ref_gain','err_gain'):
        if c[key]*65536 != round(c[key]*65536): raise ValueError('Use exact Q16 input gains')
    if c['output_gain']*Q != round(c['output_gain']*Q): raise ValueError('Use exact Q23 DAC gain')
    if int(c['limiter_q23'])!=c['limiter_q23'] or int(c['ramp_step'])!=c['ramp_step']:raise ValueError('Integer limiter/ramp required')
    if c['sample_rate']!=FS or not c['sample_boundary']: raise ValueError('Missing calibration boundary')
    if not 0 < c['limiter_q23'] < Q or not 0 <= c['ramp_step'] <= 255: raise ValueError('Invalid output limits')
    return c['ref_gain']*c['output_gain']/(c['id_gain']*c['id_err_gain'])

def pcm(path):
    fs,v=wavfile.read(path)
    if fs!=FS or v.ndim!=1 or not np.issubdtype(v.dtype,np.signedinteger): raise ValueError('Expected mono integer 24 kHz WAV')
    v=v.astype(float)/(1 << (v.dtype.itemsize*8-1))
    if np.any(abs(v)>=.9999): raise ValueError('Clipped calibration recording')
    return v

def project_l1(v,limit,cap=.95):
    """Euclidean projection onto the intersection of a symmetric box and L1 ball."""
    clipped=np.clip(v,-cap,cap)
    if np.sum(abs(clipped))<=limit:return clipped
    lo,hi=0.,float(abs(v).max())
    for _ in range(50):
        t=(lo+hi)/2
        if np.clip(abs(v)-t,0,cap).sum()>limit:lo=t
        else:hi=t
    return np.sign(v)*np.clip(abs(v)-hi,0,cap)

def solve_causal(R,b,c,l1_limit):
    """ADMM for real causal taps with box/L1 and frequency-grid magnitude bounds.

    The unitary full FFT has E*E=I on zero-padded causal vectors. This makes the
    h update one prefactored real SPD solve. Separate projections enforce the
    time-domain constraints and the out-of-band complex magnitude disks.
    """
    n=len(b);N=8192;root=np.sqrt(N)
    freq=np.abs(np.fft.fftfreq(N,1/FS))
    out=(freq<c['band_hz'][0])|(freq>c['band_hz'][1])
    rho=max(np.linalg.norm(R,ord=np.inf),1e-12)
    factor=cho_factor(R+2*rho*np.eye(n))
    z=np.zeros(n);u=np.zeros(n);v=np.zeros(N,complex);w=np.zeros(N,complex)
    bound=c['out_of_band_gain_limit']/root
    for iteration in range(1500):
        old=z.copy();oldv=v.copy()
        h=cho_solve(factor,b+rho*(z-u+(np.fft.ifft(v-w)*root).real[:n]))
        H=np.fft.fft(h,N)/root
        z=project_l1(h+u,l1_limit)
        v=H+w
        v[out]*=np.minimum(1,bound/np.maximum(abs(v[out]),1e-30))
        u+=h-z;w+=H-v
        primal=max(np.linalg.norm(h-z),np.linalg.norm(H-v))
        dual=rho*max(np.linalg.norm(z-old),np.linalg.norm(v-oldv))
        if primal<1e-7 and dual<1e-9:break
    return z,dict(solver='ADMM causal box/L1/frequency-grid',iterations=iteration+1,primal_residual=float(primal),dual_residual=float(dual))

def fit(x,d,s,c,feedback,n=128,ridge=.001):
    scale=gains(c)
    for key in ('core_peak_limit','reference_peak_bound','out_of_band_gain_limit','feedback_loop_bound','feedback_uncertainty'):
        if not np.isfinite(c[key]) or c[key]<=0:raise ValueError('Invalid '+key)
    if c['core_peak_limit']>=1 or c['reference_peak_bound']>=1 or c['ref_gain']*c['reference_peak_bound']>=1:raise ValueError('Input/core envelope must avoid saturation')
    if not 0<c['band_hz'][0]<c['band_hz'][1]<FS/2:raise ValueError('Invalid fit band')
    if not 1<=n<=750 or ridge<=0:raise ValueError('Invalid taps/ridge')
    if len(x)!=len(d) or len(x)<FS:raise ValueError('Need synchronized off records >=1 second')
    f,xx=welch(x,FS,nperseg=2048)
    _,dd=welch(d,FS,nperseg=2048)
    _,xd=csd(x,d,FS,nperseg=2048)
    coherence=np.clip(abs(xd)**2/np.maximum(xx*dd,1e-30),0,1)
    primary=xd/np.maximum(xx,max(xx)*1e-7)
    secondary=np.fft.rfft(s,2048)*scale
    E=np.exp(-2j*np.pi*f[:,None]*np.arange(n)[None,:]/FS)
    w=xx*coherence*((f>=c['band_hz'][0])&(f<=c['band_hz'][1]))
    if w.sum()<=0:raise ValueError('No coherent excitation in requested band')
    w/=w.sum()
    A=secondary[:,None]*E
    R=(A.conj().T@(w[:,None]*A)).real
    b=(A.conj().T@(w*primary)).real
    R+=np.eye(n)*ridge*max(np.trace(R)/n,1e-20)
    # Bound internal convolution for any |x_raw| <= declared envelope.
    # L1 also accounts for Q23 per-tap rounding in the final verification.
    feedback_coefficient=c['feedback_uncertainty']*abs(c['ref_gain']*c['output_gain'])*np.sum(abs(feedback))
    l1_limit=min(c['core_peak_limit']/(c['ref_gain']*c['reference_peak_bound']),
                 c['feedback_loop_bound']*.99/max(feedback_coefficient,1e-30),
                 (c['limiter_q23']/Q)*.8/(abs(c['output_gain'])*c['ref_gain']*c['reference_peak_bound']))
    h,solver=solve_causal(R,b,c,l1_limit)
    h=np.pad(h,(0,750-n))
    # Conservative frequency-grid limits, plus rigorous feedback L1 small-gain
    # bound for the measured FIR. Measurement uncertainty is a declared multiplier.
    H=np.fft.rfft(h,8192);freq=np.fft.rfftfreq(8192,1/FS)
    out=(freq<c['band_hz'][0])|(freq>c['band_hz'][1])
    feedback_bound=c['feedback_uncertainty']*abs(c['ref_gain']*c['output_gain'])*np.sum(abs(feedback))*np.sum(abs(h))
    factors=[1.,c['out_of_band_gain_limit']/max(abs(H[out]).max(),1e-30),
             c['feedback_loop_bound']/max(feedback_bound,1e-30),
             (c['limiter_q23']/Q)*.8/max(c['core_peak_limit']*abs(c['output_gain']),1e-30)]
    h*=min(factors)*.999
    q=quantize(h);hq=q/Q
    actual_loop=c['feedback_uncertainty']*abs(c['ref_gain']*c['output_gain'])*np.sum(abs(feedback))*np.sum(abs(hq))
    if actual_loop>=c['feedback_loop_bound'] or np.sum(abs(hq))*c['ref_gain']*c['reference_peak_bound']>c['core_peak_limit']:
        raise ValueError('Quantized filter violates bounds')
    if np.max(abs(np.fft.rfft(hq,8192)[out])) > c['out_of_band_gain_limit']+1e-6:
        raise ValueError('Quantized out-of-band bound violated')
    return q,dict(weighted_coherence=float(np.sum(w*coherence)),coefficient_l1=float(np.sum(abs(hq))),feedback_loop_l1_bound=float(actual_loop),post_fit_scale=float(min(factors)),ridge=ridge,taps=n,**solver)

def predict(x,d,s,q,c):
    gains(c)
    if len(x)!=len(d) or len(x)<FS:raise ValueError("Need synchronized validation >=1 second")
    # Exact integer FIR shift/inversion and clipping; direct integer convolution
    # is safe: 750 * Q^2 is below signed 64-bit capacity.
    raw=np.rint(x*Q).astype(np.int64)
    xin=np.clip((raw*round(c['ref_gain']*65536))>>16,-Q,Q-1)
    acc=np.convolve(xin,q)[:len(x)]
    unbounded=-(acc>>23);core=np.clip(unbounded,-Q,Q-1)
    gy=round(c['output_gain']*Q)
    # RTL uses the previous applied_gain on each valid output. Step is Q23
    # gain units per output sample, not an 8-bit amplitude envelope.
    ramp=c['ramp_step']
    applied=np.sign(gy)*np.minimum(np.arange(len(x))*ramp,abs(gy)) if ramp else np.r_[0,np.full(len(x)-1,gy)]
    dac=np.clip((core*applied.astype(np.int64))>>23,-Q,Q-1)
    limit=c['limiter_q23']; limited=np.clip(dac,-limit,limit)
    error=d+lfilter(s/(c['id_gain']*c['id_err_gain']),[1],limited/Q)
    start=min(FS,len(x)//2)
    db=20*np.log10(max(np.std(d[start:]),1e-15)/max(np.std(error[start:]),1e-15))
    return dict(model_reduction_db=float(db),core_saturation_count=int(np.count_nonzero(core!=unbounded)),limiter_count=int(np.count_nonzero(limited!=dac)),dac_peak_q23=int(abs(limited).max()),dac_rms_fs=float(np.std(limited/Q)),model_only=True)

def emit(path,q,c,report):
    path=Path(path);path.write_text(''.join(f'{int(v)&0xffffff:06x}\n' for v in q))
    fields=dict(format='anc-coeff-v1',type='aurras_fir',sample_rate=FS,taps=750,fnv1a32=f'{fnv(q):08x}',output_gain_q23=round(c['output_gain']*Q),ref_gain_q16=round(c['ref_gain']*65536),err_gain_q16=round(c['err_gain']*65536),limiter_q23=c['limiter_q23'],ramp_step=c['ramp_step'])
    path.with_suffix('.manifest').write_text(''.join(f'{k}={v}\n' for k,v in fields.items()))
    path.with_suffix('.json').write_text(json.dumps(dict(calibration=c,report=report,sha256=hashlib.sha256(path.read_bytes()).hexdigest()),indent=2)+'\n')

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('calibration');p.add_argument('output');p.add_argument('--taps',type=int,default=128)
    a=p.parse_args();c=json.loads(Path(a.calibration).read_text());gains(c)
    x,d=pcm(c['train_ref']),pcm(c['train_err']);vx,vd=pcm(c['validation_ref']),pcm(c['validation_err'])
    if {c['train_ref'],c['train_err']} & {c['validation_ref'],c['validation_err']}:raise ValueError('Use separate held-out recordings')
    s=read_hex(c['shat_file'])/Q
    if not c.get('feedback_measurement'):raise ValueError('Document measured feedback provenance')
    if max(abs(x).max(),abs(vx).max())>c['reference_peak_bound']:raise ValueError('Reference exceeds declared envelope')
    feedback=np.asarray(c['feedback_fir'],float)
    if feedback.ndim!=1 or not feedback.size or not np.isfinite(feedback).all() or c['feedback_uncertainty']<1 or not 0<c['feedback_loop_bound']<1:raise ValueError('Require measured feedback FIR and conservative uncertainty')
    candidates=[]
    for ridge in (.001,.01,.1,1.):
        q,r=fit(x,d,s,c,feedback,a.taps,ridge);r['validation']=predict(vx,vd,s,q,c)
        candidates.append((q,r))
    q,r=max(candidates,key=lambda pair:pair[1]['validation']['model_reduction_db'])
    # Retain failed fitting evidence; only accepted candidates receive an upload file.
    reasons=[]
    if r['validation']['dac_rms_fs']>c['dac_rms_limit_fs']:reasons.append('DAC RMS exceeds limit')
    if r['validation']['limiter_count'] or r['validation']['core_saturation_count']:reasons.append('Held-out prediction clips')
    if r['validation']['model_reduction_db']<c.get('minimum_model_reduction_db',1.):reasons.append('Insufficient held-out model reduction')
    r['input_sha256']={key:hashlib.sha256(Path(c[key]).read_bytes()).hexdigest() for key in ('train_ref','train_err','validation_ref','validation_err','shat_file')}
    audit=dict(accepted=not reasons,reasons=reasons,selected=r,candidates=[v for _,v in candidates])
    Path(a.output).with_suffix('.fit.json').write_text(json.dumps(audit,indent=2)+'\n')
    if reasons:
        print(json.dumps(audit,indent=2));raise SystemExit(2)
    r['candidates']=[v for _,v in candidates if v is not r]
    emit(a.output,q,c,r)
    print(json.dumps(r,indent=2))
if __name__=='__main__':main()
