import os
os.environ.setdefault('MPLCONFIGDIR','/tmp/objective1-mpl')
from pathlib import Path
import json,numpy as np
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
P=Path(__file__).resolve().parent;r=json.loads((P/'acoustic/summary.json').read_text())
rows=[];lines=['| Trial | Objective | Valid | Overall dB | 180–300 Hz dB | 180–1000 Hz dB | 4–12 kHz dB | Reference band change dB |','|---|---:|---|---:|---:|---:|---:|---:|']
for t in r['trials']:
 row=dict(name=t['name'],objective=t['objective'],valid=t['valid'],score=t.get('matched_reduction_db'),reference_change=t.get('matched_reference_change_db'),guard=t['guard'],diagnostics={k:v for k,v in t['markers'].items() if k.startswith('engine_')});rows.append(row)
 if t['valid']:
  values=[t['matched_reduction_db'][k] for k in ('ac_rms','low_band','injected','high')]+[t['matched_reference_change_db']['injected']]
  lines.append(f"| {t['name']} | {t['objective']} | yes | "+' | '.join(f'{v:+.3f}' for v in values)+' |')
 else:lines.append(f"| {t['name']} | {t['objective']} | **NO** | — | — | — | — | — |")
(P/'comparison.json').write_text(json.dumps(rows,indent=2)+'\n');(P/'table.md').write_text('\n'.join(lines)+'\n');print('\n'.join(lines))
fig,ax=plt.subplots(figsize=(10,5));valid=[t for t in r['trials'] if t['valid']];xs=np.arange(len(valid))
for shift,key,label in [(-.18,'injected','180–1000 Hz'),(.18,'low_band','180–300 Hz')]:ax.bar(xs+shift,[t['matched_reduction_db'][key] for t in valid],width=.36,label=label)
ax.set_xticks(xs,[t['name'] for t in valid]);ax.axhline(0,color='gray');ax.set_ylabel('Matched error reduction (dB)');ax.legend();ax.grid(axis='y',alpha=.3);fig.tight_layout();fig.savefig(P/'objective_comparison.png',dpi=150)
