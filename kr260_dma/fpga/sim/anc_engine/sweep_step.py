#!/usr/bin/env python3
"""Short synthetic 400 Hz tuning check, not an acoustic acceptance test.

Uses the same C oracle's case 0: 24 kHz, 1024 controller taps, 750 SHAT taps,
S=[eight zeros, .85, .12, -.05], d=x, 6000-count Q15 reference.
Reports the final 2000 of 4000 samples. Other oracle cases retain coverage
of resets and saturations; they are not included in the attenuation metric.
"""
import json
import math
from pathlib import Path
import re
import subprocess
import tempfile
REPO=Path(__file__).resolve().parents[4]
UP=REPO/'third_party/anc-engine'
results=[]
with tempfile.TemporaryDirectory(prefix='anc-engine-step-') as tmp:
    out=Path(tmp)
    header=(UP/'anc_core.h').read_text()
    for name, old, new in [('ANC_NUM_TAPS','32u','1024u'),('ANC_SHAT_TAPS','16u','750u'),('ANC_FS_HZ','16000u','24000u')]:
        header=re.sub(r'(#define\s+'+name+r'\s+)'+old,lambda m:m[1]+new,header)
    (out/'anc_core.c').write_text((UP/'anc_core.c').read_text().replace('int32_t  acc32;','int64_t  acc32;'))
    for shift in (29,31,32,33,34,35,36):
        (out/'anc_core.h').write_text(re.sub(r'(#define\s+ANC_GRAD_SHIFT\s+)29',lambda m:m[1]+str(shift),header))
        subprocess.run(['gcc','-O2','-fwrapv','-I'+tmp,str(Path(__file__).with_name('reference_vectors.c')),
                        str(out/'anc_core.c'),'-lm','-o',str(out/'oracle')],check=True)
        p=subprocess.run([str(out/'oracle')],capture_output=True,text=True,check=True)
        lines=iter(p.stdout.splitlines()); _,n=map(int,next(lines).split())
        for _ in range(1774): next(lines)
        frames=[list(map(int,next(lines).split())) for _ in range(n)]
        tail=frames[-2000:]
        reduction=10*math.log10(sum(v[0]**2 for v in tail)/sum(v[1]**2 for v in tail))
        results.append(dict(gradient_shift=shift,tone_reduction_db=reduction,
                            sat_out=frames[-1][3],watchdog_trips=frames[-1][6]))
print(json.dumps(results,indent=2))
