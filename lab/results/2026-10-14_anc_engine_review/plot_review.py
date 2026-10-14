"""Plot measured-input update activity and explicitly labeled model results."""
import os
os.environ.setdefault('MPLCONFIGDIR','/tmp/anc-engine-review-mpl')
import json
from pathlib import Path
import numpy as np
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
P=Path(__file__).resolve().parent
r=json.loads((P/'replay_review.json').read_text())
c=json.loads((P/'closed_loop.json').read_text())
fig,axes=plt.subplots(1,2,figsize=(12,4.7),constrained_layout=True)
for profile,label in zip(r['profiles'][:2],('Deployed Q14','Prototype Q24 (same nominal step)')):
    runs=profile['runs']
    axes[0].plot([v['frequency_hz'] for v in runs],[v['nonzero_updates'] for v in runs],'-o',label=label)
axes[0].set_yscale('symlog',linthresh=1)
axes[0].set(xlabel='Recorded host tone (Hz)',ylabel='Nonzero tap updates in 12 s',title='Recorded-input replay: update dead zone')
axes[0].legend(fontsize=8);axes[0].grid(alpha=.2)
rows=[v for v in c['runs'] if v['profile']=='q24_recorded_background']
bars=axes[1].bar([str(v['frequency_hz']) for v in rows],[v['model_reduction_db'] for v in rows],color='#3278a5')
axes[1].bar_label(bars,fmt='%.2f dB')
axes[1].set(ylim=(0,11),xlabel='Tone in recorded background (Hz)',ylabel='Total error RMS reduction (dB)',title='Q24 closed-loop MODEL — not hardware results')
axes[1].grid(axis='y',alpha=.2)
fig.suptitle('anc-engine review: fractional updates restore learning; physical validation remains')
fig.savefig(P/'review_summary.png',dpi=160)
