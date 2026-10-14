"""Reproduce Q14 dead-zone diagnosis and evaluate fractional-weight prototypes.

Uses unmodified vendored upstream as source, generated copies in /tmp only.
Candidate Q24 changes representation, not nominal mu: Q14 shift34 -> Q24 shift24.
Neither candidate nor aggressive-Q14 is deployed. Replay error is prerecorded;
reported output activity cannot establish physical attenuation.
"""
import json
import re
import subprocess
import tempfile
from pathlib import Path
import numpy as np
from scipy.io import wavfile

HERE=Path(__file__).resolve().parent
REPO=HERE.parents[2]
DATA=REPO/'lab/results/2026-10-14_three_core_tone_sweep_75pct'
UP=REPO/'third_party/anc-engine'
def configure(out,q,shift):
    h=(UP/'anc_core.h').read_text()
    for name,value in dict(ANC_NUM_TAPS='1024u',ANC_SHAT_TAPS='750u',ANC_FS_HZ='24000u',ANC_WEIGHT_Q=str(q),ANC_GRAD_SHIFT=str(shift)).items():
        h,n=re.subn(r'(#define\s+'+name+r'\s+)\S+',lambda m:m[1]+value,h)
        assert n==1,name
    (out/'anc_core.h').write_text(h)
    c=(UP/'anc_core.c').read_text().replace('int32_t  acc32;','int64_t  acc32;')
    c=c.replace('#define RING_MASK','uint64_t review_updates, review_nonzero, review_max_product;\n#define RING_MASK')
    needle='int32_t dw   = (int32_t)((grad + rnd) >> sh);'
    assert needle in c
    c=c.replace(needle,needle+'\n                review_updates++; if(dw)review_nonzero++;\n                uint64_t mag=(uint64_t)(grad<0?-grad:grad)/ANC_MU_Q15;\n                if(mag>review_max_product)review_max_product=mag;')
    (out/'anc_core.c').write_text(c)
    subprocess.run(['gcc','-O3','-Wall','-Wextra','-fwrapv','-I'+str(out),str(HERE/'replay.c'),str(out/'anc_core.c'),'-lm','-o',str(out/'replay')],check=True)

def pcm_q15(path):
    fs,x=wavfile.read(path);assert fs==24000 and x.dtype==np.int32
    # scipy stores 24-bit PCM left-justified. Raw Q23 -> input gain .5 -> Q15.
    return (x.astype(np.int64)>>17).astype('<i2')

def main():
    hexes=np.array([int(s,16) for s in (DATA/'fresh_id_shat.hex').read_text().splitlines()],dtype=np.int64)
    q23=((hexes^0x800000)-0x800000)
    sh=(q23>>8).astype('<i2');assert len(sh)==750
    info={'source_capture':str(DATA),'shat_nonzero_q23':int(np.count_nonzero(q23)),
          'shat_nonzero_q15':int(np.count_nonzero(sh)),'profiles':[],
          'note':'Recorded-input replay has fixed error; not a closed-loop attenuation measurement.'}
    with tempfile.TemporaryDirectory(prefix='anc-engine-review-') as tmp:
        tmp=Path(tmp)
        inputs={}
        for hz in range(200,1001,100):
            name=f'{hz}hz_engine'
            m=dict(s.split('=',1) for s in (DATA/(name+'_markers.txt')).read_text().splitlines())
            a,b=int(m['anc_first_frame']),int(m['anc_last_frame'])+1
            x,e=(pcm_q15(DATA/(name+'_'+side+'.wav'))[a:b] for side in ('left','right'))
            path=tmp/(name+'.pcm');path.write_bytes(sh.tobytes()+np.column_stack((x,e)).astype('<i2').tobytes())
            inputs[hz]=(path,len(x))
        for name,q,shift in [('deployed_q14',14,34),('fractional_q24',24,24),('larger_step_q14',14,29)]:
            out=tmp/name;out.mkdir();configure(out,q,shift)
            runs=[]
            for hz,(path,n) in inputs.items():
                p=subprocess.run([str(out/'replay'),str(path),str(out/'y.pcm'),str(n)],capture_output=True,text=True,check=True)
                r=json.loads(p.stdout);r['frequency_hz']=hz;runs.append(r)
                print(name,hz,'nonzero updates',r['nonzero_updates'],'peak Q15',r['peak_y_q15'],flush=True)
            info['profiles'].append(dict(name=name,weight_q=q,gradient_shift=shift,runs=runs))
            (HERE/'replay_review.json').write_text(json.dumps(info,indent=2)+'\n')
    print('REPLAY_REVIEW_COMPLETE',flush=True)

if __name__=='__main__':main()
