"""Export typed runtime contracts for the frozen FIR and bounded preflight."""
from pathlib import Path
import json,hashlib
import numpy as np
P=Path(__file__).resolve().parent
src=P.parent/'2026-11-12_reference_only_fir'
m=json.loads((src/'manifest.json').read_text())
assert m['taps']==256 and m['coefficient_fraction']==29 and m['simulation_candidate_accepted']
assert hashlib.sha256((src/'coefficients.hex').read_bytes()).hexdigest()==m['coefficient_sha256']
c=np.array([int(v,16) for v in (src/'coefficients.hex').read_text().split()],dtype=np.int64);c=np.where(c>=2**23,c-2**24,c)
records=[]
for name,scale in [('quarter',.25),('full',1.)]:
 q=np.rint(c*scale).astype(np.int64);words=q&0xffffff;h=2166136261
 for v in words:
  for b in range(3):h=((h^((int(v)>>(8*b))&255))*16777619)&0xffffffff
 file=P/(name+'.hex');file.write_text(''.join(f'{v:06x}\n' for v in words))
 for state,g in [('off',0),('on',8388607)]:
  (P/(name+'_'+state+'.manifest')).write_text(f'format=reference-only-fir-v1\ntaps=256\nsample_rate=24000\nfnv1a32={h:08x}\ncoefficient_fraction=29\nramp_step_q16=64\nref_gain_q16=65536\noutput_enable_q23={g}\nlimiter_q23=65536\nguard_q23=58982\n')
 records.append({'name':name,'coefficient_scale':scale,'fnv1a32':f'{h:08x}','sha256':hashlib.sha256(file.read_bytes()).hexdigest()})
(P/'coefficient_provenance.json').write_text(json.dumps({'source_manifest':str(src/'manifest.json'),'source_sha256':m['coefficient_sha256'],'variants':records},indent=2)+'\n')
