from pathlib import Path
import json,csv,hashlib,subprocess
import numpy as np
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
P=Path(__file__).resolve().parent;ROOT=P.parents[2]
items=json.loads((P/'stimuli.json').read_text());caps=json.loads((P/'captures.json').read_text());rows=[]
for item in items:
 n=item['name'];r=json.loads((P/(n+'_analysis/comparison.json')).read_text());rows.append(r)
 assert all(caps[n][state]['valid'] for state in ('off','on'))
 assert r['matlab_mex_replay_mismatches']==0 and r['native_matlab_prefix_mismatches']==0
 assert not r['model_external_guard_trip']
 assert hashlib.sha256((ROOT/item['source']).read_bytes()).hexdigest()==item['source_sha256']
report={'waves':rows,'total_on_transactions':sum(r['transactions'] for r in rows),'valid_captures':10,'baseline_on_pairs':5,'guard_trips':0,'controller_replay_mismatches':0,'score_band_hz':[180,1000],'matched_performance_usable':[r['wave'] for r in rows if r['alignment']['usable']],'restored':json.loads((P/'restored.json').read_text()),'simulation_checks':json.loads((P/'model_checks.json').read_text())}
(P/'report.json').write_text(json.dumps(report,indent=2)+'\n')
keys=['wave','fpga_overall_reduction_db','matlab_overall_reduction_db','fpga_band180_1000_reduction_db','matlab_band180_1000_reduction_db','matlab_mex_replay_mismatches']
with (P/'comparison.csv').open('w') as f:
 w=csv.DictWriter(f,fieldnames=keys+['matched_comparison_usable']);w.writeheader()
 for r in rows:w.writerow({**{k:r[k] for k in keys},'matched_comparison_usable':r['alignment']['usable']})
fig,axs=plt.subplots(1,2,figsize=(13,5));labels=['Airplane','City noise','City park','Factory fan','Synthetic'];idx=np.arange(5)
for ax,key,title in zip(axs,['overall','band180_1000'],['Overall error RMS','180–1000 Hz error RMS']):
 h=[r['fpga_'+key+'_reduction_db'] if r['alignment']['usable'] else np.nan for r in rows];m=[r['matlab_'+key+'_reduction_db'] if r['alignment']['usable'] else np.nan for r in rows]
 b1=ax.bar(idx-.18,h,.36,label='FPGA measured');b2=ax.bar(idx+.18,m,.36,label='MATLAB predicted');ax.bar_label(b1,fmt='%.2f',padding=3,fontsize=9);ax.bar_label(b2,fmt='%.2f',padding=3,fontsize=9)
 ax.text(2,.3,'Inconclusive',ha='center',fontsize=9,rotation=90);ax.axhline(0,color='gray',lw=.7);ax.set_xticks(idx,labels,rotation=20);ax.set_title(title);ax.set_ylabel('Reduction (dB; negative = growth)');ax.grid(axis='y',alpha=.25);ax.legend()
fig.suptitle('Five-wave FxLMS: 24-second adaptation, final-six-second score\nMatched baseline; city-park alignment rejected; exact replay errors: 0');fig.tight_layout();fig.savefig(P/'comparison.png',dpi=150);plt.close(fig)
files=[P/'capture_shat.hex',ROOT/'matlab/fxlms_wave_mex.c',P/'run_wave_comparison.m',P/'prepare_comparison.py',P/'capture_waves.py',P/'check_model.m',P/'report.json']
prov={'base_commit':subprocess.check_output(['git','rev-parse','HEAD'],text=True,cwd=ROOT).strip(),'hashes':{str(f.relative_to(ROOT)):hashlib.sha256(f.read_bytes()).hexdigest() for f in files},'secondary_path_source':'lab/results/2026-11-11_secondary_delay_validation/measured_paths.mat','secondary_path_sha256':hashlib.sha256((P.parent/'2026-11-11_secondary_delay_validation/measured_paths.mat').read_bytes()).hexdigest()}
(P/'provenance.json').write_text(json.dumps(prov,indent=2)+'\n');print('FIVE_WAVE_CHECK_PASS',report['total_on_transactions'])
