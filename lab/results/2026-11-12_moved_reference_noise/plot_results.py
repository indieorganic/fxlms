from pathlib import Path
import json
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

p = Path(__file__).resolve().parent
r = json.loads((p/'algorithm_comparison.json').read_text())
c = json.loads((p/'causality.json').read_text())
fig, axes = plt.subplots(1, 2, figsize=(12, 4.5), constrained_layout=True)
rows = [next(x for x in r['results'] if x['dataset']=='validation' and x['algorithm']==a)
        for a in ['FPGA', 'q23_fixed', 'float_fixed', 'normalized_float']]
axes[0].bar(range(4), [x['band_db'] for x in rows], color=['#555555','#4888ba','#4888ba','#4888ba'])
axes[0].set_xticks(range(4), ['FPGA\nmeasured', 'Q23\nmodel', 'Float fixed\nmodel', 'Normalized\nmodel'])
axes[0].axhline(0, color='black', linewidth=.7)
axes[0].set_ylim(-.25, 1.2)
axes[0].set_ylabel('180–1000 Hz reduction (dB)')
axes[0].set_title('Held-out noise: final six seconds')
for i,x in enumerate(rows):
    axes[0].annotate(f"{x['band_db']:.3f}", (i,x['band_db']), xytext=(0,5 if x['band_db']>=0 else -14), textcoords='offset points', ha='center')
rows=c['held_out_prediction']
axes[1].plot([x['reference_delay_samples'] for x in rows], [x['validation_prediction_reduction']['band180_1000_db'] for x in rows], 'o-')
axes[1].axvline(25,color='#cc6633',linestyle='--',label='Secondary peak + schedule')
axes[1].axvspan(-48,0,color='gray',alpha=.12,label='Future reference allowed')
axes[1].set_xlabel('Added reference delay (samples at 24 kHz)')
axes[1].set_ylabel('180–1000 Hz prediction reduction (dB)')
axes[1].set_title('Held-out prediction; not a cancellation bound')
axes[1].legend(fontsize=8)
fig.savefig(p/'summary.png',dpi=160)
