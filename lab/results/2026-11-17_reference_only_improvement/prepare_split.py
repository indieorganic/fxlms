"""Freeze record groups and selection rules before model fitting."""
from pathlib import Path
import hashlib,json
P=Path(__file__).resolve().parent;R=P.parents[2]
rows=[]
def add(role,group,base,name,start,stop):
 row={'role':role,'group':group,'name':name,'start_seconds':start,'stop_seconds':stop}
 for side in ('left','right'):
  f=R/'lab/results'/base/(name+'_'+side+'.wav');row[side]=str(f.relative_to(R));row[side+'_sha256']=hashlib.sha256(f.read_bytes()).hexdigest() if f.exists() else None
 rows.append(row)
add('fit','fresh_noise_seed_train','2026-11-12_moved_reference_noise','train_off',4,28)
for name in ['airplaneinterior','citynoise','factoryfan']:add('fit',name,'2026-11-12_reference_only_real_noise',name+'_r1_off',5,26)
for name in ['selection_flat','selection_low']:add('selection',name,'2026-11-17_reference_only_improvement',name,1,29)
p=P/'split.json';assert not p.exists()
p.write_text(json.dumps({'paths_file':'lab/results/2026-11-17_reference_only_paths/measured_paths.mat','path_quality_file':'lab/results/2026-11-17_reference_only_paths/averaging_report.json','records':rows,'historical_data_status':'Previously inspected development data, not independent validation. Other repeats of each source remain in the same development group.','selection_policy':{'mean_band_improvement_db':.5,'minimum_per_record_band_improvement_db':0,'max_overall_regression_db':.2,'max_outband_regression_db':.2,'design_peak_fs':.0035,'feedback_bound':.35},'final_test':'Not captured until coefficients are frozen. Requires new seeds or new source content and a later independent session; cannot be replaced by historical repeated clips.','candidate_grid':{'taps':256,'effort':[.01,.1],'ridge':.01,'objectives':['band','low_emphasis'],'methods':['radial','constrained','constrained_zero_dc']},'selection_stimuli':{'selection_flat':{'seed':17111701,'band_hz':[180,1000]},'selection_low':{'seed':17111702,'band_hz':[180,400]}},'fixed_level':{'host_volume_percent':50,'stimulus_peak_fs':.04,'ref_gain':1,'err_gain':.5}},indent=2)+'\n')
