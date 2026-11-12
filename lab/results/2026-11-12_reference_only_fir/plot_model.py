from pathlib import Path
import json
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

p=Path(__file__).resolve().parent
r=json.loads((p/'model_report.json').read_text())
fig,ax=plt.subplots(1,2,figsize=(12,4.5),constrained_layout=True)
lengths=sorted({z['taps'] for z in r['candidates']})
best=[max(z['metrics']['band_db'] for z in r['candidates'] if z['taps']==n and z['eligible']) for n in lengths]
ax[0].bar([str(n) for n in lengths],best,color=['#df8c36' if n==r['selected']['taps'] else '#5791b7' for n in lengths])
ax[0].set_xlabel('FIR taps (orange = selected)');ax[0].set_ylabel('180–1000 Hz reduction (dB)')
ax[0].set_title('Training holdout: best eligible per length')
variants=[('Nominal',r['validation']),('No feedback',r['quantized_no_feedback'])]+[(x['name'].replace('_','\n'),x) for x in r['sensitivity'] if x['name'] in ('delay_plus1','delay_minus1','feedback_times2')]
for j,(key,offset) in enumerate([('band_db',-.18),('overall_db',.18)]):
    ax[1].bar([i+offset for i in range(len(variants))],[v[key] for _,v in variants],width=.35,label='180–1000 Hz' if j==0 else 'Overall')
ax[1].set_xticks(range(len(variants)),[n for n,_ in variants],fontsize=8)
ax[1].set_ylabel('Reduction (dB)');ax[1].set_ylim(0,1.7);ax[1].set_title('Validation recording: quantized simulation');ax[1].legend()
fig.savefig(p/'model_summary.png',dpi=160)
