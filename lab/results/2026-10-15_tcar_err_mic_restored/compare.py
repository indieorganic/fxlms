"""Compare identical filtered TCAR playback before/after the error mic change."""
from pathlib import Path
import json,hashlib
import numpy as np
P=Path(__file__).resolve().parent
OLD=P.parent/'2026-10-15_tcar_check/bandlimited'
assert (P/'source.wav').read_bytes()==(OLD/'source.wav').read_bytes()
out={}
for label,d in [('previous',OLD),('restored',P)]:
 a=json.loads((d/'analysis.json').read_text());c=json.loads((d/'capture.json').read_text())
 assert c['complete'] and c['controls_final']==[0,0,1] and not c['volume_events']
 out[label]={}
 for side in ('left','right'):
  v=[a['runs'][n][side] for n in ('noise1','noise2')]
  out[label][side]=dict(quiet_rms=a['quiet'][side]['rms'],quiet_band_rms=a['quiet'][side]['band_rms'],peak=max(x['levels']['peak'] for x in v),rms=[x['levels']['rms'] for x in v],band_rise_db=[x['levels']['noise_over_quiet_db']['band'] for x in v],clipped=sum(x['levels']['clipped_samples'] for x in v),source_alignment_valid=[x['alignment']['valid'] for x in v],source_transfer=[x['source_transfer'] for x in v])
(P/'comparison.json').write_text(json.dumps(out,indent=2)+'\n')
print(json.dumps(out,indent=2))
