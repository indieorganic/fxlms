"""Confirm recorded-input dead zone and Q24 prototype against C at RTL level.

Uses isolated generated copies: deployed RTL is never edited. Each profile
compares 24,000 outputs, per-frame telemetry and all final weights.
"""
import json
import subprocess
import tempfile
import numpy as np
from review import HERE,REPO,DATA,UP,configure,pcm_q15

rtl=(REPO/'kr260_dma/fpga/rtl/anc_engine_core.sv').read_text()
prototype=rtl.replace('parameter integer GRAD_SHIFT=(TAPS>32 ? 34 : 29)',
    'parameter integer WEIGHT_Q=24, GRAD_SHIFT=(TAPS>32 ? 34 : 29)-(WEIGHT_Q-14)')
prototype=prototype.replace('(acc_y + 64\'sd8192) >>> 14',"(acc_y + (64'sd1 << (WEIGHT_Q-1))) >>> WEIGHT_Q")
prototype=prototype.replace('weight_next>65536',"weight_next>(64'sd4 << WEIGHT_Q)")
prototype=prototype.replace('weights[ua2]<=65536',"weights[ua2]<=32'(64'sd4 << WEIGHT_Q)")
prototype=prototype.replace('weight_next< -65536',"weight_next< -(64'sd4 << WEIGHT_Q)")
prototype=prototype.replace('weights[ua2]<=-65536',"weights[ua2]<=-32'(64'sd4 << WEIGHT_Q)")
prototype='// REVIEW PROTOTYPE ONLY: Q24 weights; not built or deployed to hardware.\n'+prototype
prototype=prototype.replace('// Q15 audio, Q14 weights, upstream normalization/differencing/watchdogs.',
    '// Q15 audio, parameterized weight precision, upstream normalization/differencing/watchdogs.')
(HERE/'anc_engine_q24_prototype.sv').write_text(prototype)
hexes=np.array([int(s,16) for s in (DATA/'fresh_id_shat.hex').read_text().splitlines()],dtype=np.int64)
sh=(((hexes^0x800000)-0x800000)>>8).astype('<i2')
marks=dict(s.split('=',1) for s in (DATA/'200hz_engine_markers.txt').read_text().splitlines())
start=int(marks['anc_first_frame'])
n=24000
x,e=(pcm_q15(DATA/('200hz_engine_'+s+'.wav'))[start:start+n] for s in ('left','right'))
results=[]
with tempfile.TemporaryDirectory(prefix='anc-engine-rtl-review-') as tmp:
    tmp=__import__('pathlib').Path(tmp)
    data=tmp/'recorded.pcm';data.write_bytes(sh.tobytes()+np.column_stack((x,e)).astype('<i2').tobytes())
    for name,q,shift,source in [('deployed_q14',14,34,rtl),('fractional_q24',24,24,prototype)]:
        out=tmp/name;out.mkdir();configure(out,q,shift)
        vectors=out/'vectors.txt'
        result=subprocess.run([str(out/'replay'),str(data),str(out/'y.pcm'),str(n),'0','.5','0',str(vectors)],capture_output=True,text=True,check=True)
        stats=json.loads(result.stdout)
        (out/'core.sv').write_text(source)
        tb=(REPO/'kr260_dma/fpga/tb/tb_anc_engine_core.sv').read_text().replace('c<5','c<1')
        (out/'tb.sv').write_text(tb)
        with (HERE/(name+'_rtl_compile.txt')).open('w') as log:
            subprocess.run(['verilator','--binary','--timing','-Wno-fatal','-j','2','--top-module','tb_anc_engine_core','--Mdir',str(out/'obj'),str(out/'tb.sv'),str(out/'core.sv')],stdout=log,stderr=subprocess.STDOUT,check=True)
        sim=subprocess.run([str(out/'obj/Vtb_anc_engine_core'),'+vectors='+str(vectors)],capture_output=True,text=True,check=True)
        (HERE/(name+'_rtl_test.txt')).write_text(sim.stdout+sim.stderr)
        print(name,sim.stdout,flush=True)
        results.append(dict(profile=name,c_model=stats,rtl_result=sim.stdout))
        (HERE/'rtl_replay.json').write_text(json.dumps(results,indent=2)+'\n')
