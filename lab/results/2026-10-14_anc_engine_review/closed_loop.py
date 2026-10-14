"""Synthetic closed-loop feasibility from recorded tone amplitudes and SHAT.

Not hardware attenuation. Primary x/d sinusoids are fitted to ANC-off data;
assume the identified path scales by live_gain/id_gain = .5. An extra sample
is inserted for causal plant feedback. Model errors, nonlinear speaker behavior
are not fully represented. Additional replayed-background cases retain recorded
noise. DAC limiter is represented by limiting internal Q15 y to +/-16384,
equivalent to .0078125 FS after the .015625 live gain. Host guard not modeled.
Supervisor-off is diagnostic only; quantized-zero residual is not infinite dB.
"""
import json
import subprocess
import tempfile
from pathlib import Path
import numpy as np
from review import HERE,DATA,configure,pcm_q15

hexes=np.array([int(s,16) for s in (DATA/'fresh_id_shat.hex').read_text().splitlines()],dtype=np.int64)
sh=(((hexes^0x800000)-0x800000)>>8).astype('<i2')
n=288000
results=[]
with tempfile.TemporaryDirectory(prefix='anc-engine-closed-') as tmp:
    tmp=Path(tmp);inputs={};noisy_inputs={}
    for hz in range(200,1001,100):
        name=f'{hz}hz_engine';m=dict(s.split('=',1) for s in (DATA/(name+'_markers.txt')).read_text().splitlines())
        a=int(m['anc_first_frame'])-60000;b=a+48000
        phase=2*np.pi*hz*np.arange(48000)/24000
        fit=np.column_stack((np.sin(phase),np.cos(phase),np.ones_like(phase)))
        phase=2*np.pi*hz*np.arange(n)/24000
        design=np.column_stack((np.sin(phase),np.cos(phase)))
        pair=[]
        for side in ('left','right'):
            v=pcm_q15(DATA/(name+'_'+side+'.wav'))[a:b]
            coeff=np.linalg.lstsq(fit,v,rcond=None)[0]
            pair.append(np.rint(design@coeff[:2]).astype('<i2'))
        p=tmp/f'{hz}.pcm';p.write_bytes(sh.tobytes()+np.column_stack(pair).astype('<i2').tobytes());inputs[hz]=p
        raw=[np.tile(pcm_q15(DATA/(name+'_'+side+'.wav'))[a:b],6) for side in ('left','right')]
        p=tmp/f'{hz}_noise.pcm';p.write_bytes(sh.tobytes()+np.column_stack(raw).astype('<i2').tobytes());noisy_inputs[hz]=p
    for name,q,shift,disable_sup in [('q14',14,34,False),('q24',24,24,False),('q24_no_supervisor',24,24,True)]:
        out=tmp/name;out.mkdir();configure(out,q,shift)
        if disable_sup:
            p=out/'anc_core.c';c=p.read_text();assert 'else if (sup_over >= ANC_SUP_HOLD)' in c
            p.write_text(c.replace('else if (sup_over >= ANC_SUP_HOLD)','else if (0 && sup_over >= ANC_SUP_HOLD)'))
            subprocess.run(['gcc','-O3','-fwrapv','-I'+str(out),str(HERE/'replay.c'),str(p),'-lm','-o',str(out/'replay')],check=True)
        for hz,p in inputs.items():
            run=subprocess.run([str(out/'replay'),str(p),str(out/'y.pcm'),str(n),'1','.5','0','','16384'],capture_output=True,text=True,check=True)
            r=json.loads(run.stdout);r.update(profile=name,frequency_hz=hz,plant_scale=.5,extra_delay_samples=1)
            results.append(r)
            print(name,hz,'model reduction',r['model_reduction_db'],'sup',r['telemetry'][9],'sat',r['telemetry'][0],flush=True)
            (HERE/'closed_loop.json').write_text(json.dumps({'limitations':__doc__,'runs':results},indent=2)+'\n')
    # Small robustness check around the proposed Q24 model, supervisor unchanged.
    out=tmp/'q24'
    for hz in (300,500,800):
        for scale,delay in ((.25,0),(1.,0),(.5,3),(-.5,0)):
            run=subprocess.run([str(out/'replay'),str(inputs[hz]),str(out/'y.pcm'),str(n),'1',str(scale),str(delay),'','16384'],capture_output=True,text=True,check=True)
            r=json.loads(run.stdout);r.update(profile='q24_mismatch',frequency_hz=hz,plant_scale=scale,extra_delay_samples=delay+1)
            results.append(r)
            print('mismatch',hz,scale,delay,'reduction',round(r['model_reduction_db'],2),flush=True)
            (HERE/'closed_loop.json').write_text(json.dumps({'limitations':__doc__,'runs':results},indent=2)+'\n')
    for hz in (200,400,600,1000):
        run=subprocess.run([str(out/'replay'),str(noisy_inputs[hz]),str(out/'y.pcm'),str(n),'1','.5','0','','16384'],capture_output=True,text=True,check=True)
        r=json.loads(run.stdout);r.update(profile='q24_recorded_background',frequency_hz=hz,plant_scale=.5,extra_delay_samples=1)
        results.append(r)
        print('recorded background',hz,'RMS reduction',r['model_reduction_db'],'sat',r['telemetry'][0],'sup',r['telemetry'][9],flush=True)
        (HERE/'closed_loop.json').write_text(json.dumps({'limitations':__doc__,'runs':results},indent=2)+'\n')
