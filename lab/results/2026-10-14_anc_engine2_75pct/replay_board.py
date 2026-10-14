"""Check FXE2 recorded inputs against independently configured vendored C."""
from pathlib import Path
import json,re,subprocess,tempfile
import numpy as np
from scipy.io import wavfile
HERE=Path(__file__).resolve().parent;REPO=HERE.parents[2]
UP=REPO/'third_party/anc-engine'
HARNESS=r'''
#include "anc_core.h"
#include <stdio.h>
#include <stdlib.h>
extern unsigned long long nz,maxdw,wp;
int main(int argc,char **argv){
 if(argc!=2)return 1;
 FILE *f=fopen(argv[1],"rb");if(!f)return 1;
 int16_t sh[750],xe[2];if(fread(sh,2,750,f)!=750)return 1;
 anc_set_shat(sh,750);anc_init();unsigned n=0,peak=0;int32_t tm[ANC_TM_COUNT];
 while(fread(xe,2,2,f)==2){int y=anc_process(xe[0],xe[1]);if(abs(y)>(int)peak)peak=abs(y);n++;}
 anc_get_telemetry(tm,ANC_TM_COUNT);
 printf("{\"samples\":%u,\"peak_y\":%u,\"nonzero_updates\":%llu,\"max_update\":%llu,\"weight_peak\":%llu,\"telemetry\":[",n,peak,nz,maxdw,wp);
 for(int k=0;k<ANC_TM_COUNT;k++){printf("%s%d",k?",":"",tm[k]);}
 puts("]}");return 0;
}
'''
results=[]
with tempfile.TemporaryDirectory(prefix='engine2-replay-') as tmp:
    tmp=Path(tmp);h=(UP/'anc_core.h').read_text()
    for name,v in dict(ANC_NUM_TAPS='1024u',ANC_SHAT_TAPS='750u',ANC_FS_HZ='24000u',ANC_WEIGHT_Q='24',ANC_GRAD_SHIFT='24').items():
        h,n=re.subn(r'(#define\s+'+name+r'\s+)\S+',lambda m:m[1]+v,h);assert n==1
    c=(UP/'anc_core.c').read_text().replace('int32_t  acc32;','int64_t  acc32;').replace('int armed = (x_pow > ANC_WD_X_FLOOR);','int armed = 0;')
    c=c.replace('#define RING_MASK','unsigned long long nz,maxdw,wp;\n#define RING_MASK')
    c=c.replace('int32_t dw   = (int32_t)((grad + rnd) >> sh);','int32_t dw   = (int32_t)((grad + rnd) >> sh);\n nz+=dw!=0; unsigned long long a=dw<0?-(int64_t)dw:dw;if(a>maxdw)maxdw=a;')
    c=c.replace('w_q14[k] = clamp_w(w_q14[k] - dw);','w_q14[k] = clamp_w(w_q14[k] - dw);\n unsigned long long b=w_q14[k]<0?-(int64_t)w_q14[k]:w_q14[k];if(b>wp)wp=b;')
    for name,text in [('anc_core.h',h),('anc_core.c',c),('main.c',HARNESS)]: (tmp/name).write_text(text)
    subprocess.run(['gcc','-O3','-Wall','-Wextra','-fwrapv','-I'+str(tmp),str(tmp/'main.c'),str(tmp/'anc_core.c'),'-o',str(tmp/'replay')],check=True)
    for hz in [200,500]:
        marks=dict(s.split('=',1) for s in (HERE/f'{hz}hz_engine_markers.txt').read_text().splitlines())
        a,b=int(marks['anc_first_frame']),int(marks['anc_last_frame'])+1
        q=np.array([int(s,16) for s in (HERE/'fresh_id_shat.hex').read_text().splitlines()],dtype=np.int64);q=(q^0x800000)-0x800000
        scale=float(marks['engine_shat_scale']);q=q*scale
        q=(np.sign(q)*np.floor(abs(q)+.5)).astype(np.int64)
        inputs=[]
        for side in ['left','right']:
            fs,v=wavfile.read(HERE/f'{hz}hz_engine_{side}.wav');assert fs==24000
            inputs.append((v.astype(np.int64)[a:b]>>17).astype('<i2'))
        path=tmp/'input.pcm';path.write_bytes((q>>8).astype('<i2').tobytes()+np.column_stack(inputs).astype('<i2').tobytes())
        model=json.loads(subprocess.check_output([str(tmp/'replay'),str(path)],text=True))
        names=['sat_out','sat_aux','w_clamps','wd_trips','wd_muted','fxd_pow','x_pow','e_pow','norm_shift','sup_trips','y_pow']
        differences={k:[int(marks['engine_'+k]),v] for k,v in zip(names,model['telemetry']) if int(marks['engine_'+k])!=v}
        for k in ['samples','nonzero_updates','max_update','weight_peak']:
            if int(marks['engine_'+k])!=model[k]:differences[k]=[int(marks['engine_'+k]),model[k]]
        results.append(dict(hz=hz,differences=differences,model=model));print(hz,differences,flush=True)
    (HERE/'hardware_replay.json').write_text(json.dumps(results,indent=2)+'\n')
assert all(not r['differences'] for r in results),results
print('ENGINE2_HARDWARE_REPLAY_PASS')
