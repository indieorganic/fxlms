"""Summarize matched TCAR tuning runs; positive dB means reduced error."""
import os
os.environ.setdefault('MPLCONFIGDIR','/tmp/tcar-tuning-mpl')
from pathlib import Path
import json
import numpy as np
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
P=Path(__file__).resolve().parent
r=json.loads((P/'acoustic/summary.json').read_text());rows=[]
for t in r['trials']:
 m=t['markers'];row=dict(name=t['name'],phase=t['phase'],gain_q23=t['gain_q23'],valid=t['valid'],score=t.get('matched_reduction_db'),reference_change=t.get('matched_reference_change_db'),dac_peak_q23=t['guard']['max_dac_peak_q23'],diagnostics={k:v for k,v in m.items() if k.startswith('engine_')},stimulus_sha256=t['stimulus_sha256'])
 if t['valid']:
  row['reference_adjusted_score']={k:t['matched_reduction_db'][k]-t['matched_reference_change_db'][k] for k in t['matched_reduction_db']}
 rows.append(row)
(P/'analysis.json').write_text(json.dumps(rows,indent=2)+'\n')
lines=['| Phase | Output gain Q23 | Valid | 180–1000 Hz dB | 180–300 Hz dB | Overall dB | 4–12 kHz dB | Reference band change dB |','|---|---:|---|---:|---:|---:|---:|---:|']
for x in rows:
 if x['valid']:
  d=x['score'];v=[d[k] for k in ('injected','low_band','ac_rms','high')]+[x['reference_change']['injected']]
  lines.append(f"| {x['phase']} | {x['gain_q23']} | yes | "+' | '.join(f'{a:+.3f}' for a in v)+' |')
 else:lines.append(f"| {x['phase']} | {x['gain_q23']} | **NO** | — | — | — | — | — |")
(P/'table.md').write_text('\n'.join(lines)+'\n');print('\n'.join(lines),flush=True)
fig,axs=plt.subplots(1,2,figsize=(12,5))
for ax,phase in zip(axs,('screen','confirm')):
 subset=[x for x in rows if x['valid'] and x['phase']==phase]
 for key,label in [('injected','180–1000 Hz'),('low_band','180–300 Hz')]:
  ax.scatter([x['gain_q23'] for x in subset],[x['score'][key] for x in subset],label=label)
 ax.axhline(0,color='gray',linewidth=.8);ax.set_title(phase);ax.set_xlabel('Output gain Q23 integer');ax.set_ylabel('Matched error reduction (dB)');ax.grid(alpha=.3);ax.legend()
fig.tight_layout();fig.savefig(P/'gain_comparison.png',dpi=150)
