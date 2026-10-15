"""Compare mono setup with immediately preceding setup, using identical analysis."""
from pathlib import Path
import json,hashlib
import numpy as np
P=Path(__file__).resolve().parent;old=json.loads((P.parent/'2026-10-15_host_noise_mic_check/analysis.json').read_text());new=json.loads((P/'analysis.json').read_text());capture=json.loads((P/'capture.json').read_text())
assert capture['complete'] and not capture['volume_events'] and capture['controls_final']==[0,0,1]
assert 'ref_input_gain=0.5000 err_input_gain=0.5000' in capture['status_final']
rows=[];report={}
for side,name in [('left','Reference'),('right','Error')]:
 def avg(r,path):return float(np.mean([path(v[side]) for v in r['runs'].values()]))
 v=dict(quiet_rms=new['quiet'][side]['rms'],quiet_rms_change_db=float(20*np.log10(new['quiet'][side]['rms']/old['quiet'][side]['rms'])),quiet_band_change_db=float(20*np.log10(new['quiet'][side]['band_rms']/old['quiet'][side]['band_rms'])),max_peak=max(v[side]['levels']['peak'] for v in new['runs'].values()),rms=avg(new,lambda v:v['levels']['rms']),old_rms=avg(old,lambda v:v['levels']['rms']),min_headroom_db=min(v[side]['levels']['headroom_db'] for v in new['runs'].values()),non_tone_rise_db=avg(new,lambda v:v['levels']['noise_over_quiet_db']['non_tone']),old_non_tone_coherence=avg(old,lambda v:v['source_transfer']['non_tone_median_coherence']),non_tone_coherence=avg(new,lambda v:v['source_transfer']['non_tone_median_coherence']),clips=sum(v[side]['levels']['clipped_samples'] for v in new['runs'].values()))
 report[name]=v
 rows.append(f"| {name} | {v['max_peak']*100:.2f}% | {v['rms']*100:.2f}% | {v['min_headroom_db']:.2f} dB | {v['clips']} | {v['non_tone_coherence']:.3f} |")
(P/'comparison.json').write_text(json.dumps(report,indent=2)+'\n')
(P/'table.md').write_text('| Mic | Maximum peak | Mean playback RMS | Minimum headroom | Clipped samples | Non-tone source coherence |\n|---|---:|---:|---:|---:|---:|\n'+'\n'.join(rows)+'\n')
print(json.dumps(report,indent=2))
for label,v in new['runs'].items():print(label,'rms ratio',v['err_minus_ref_rms_db'],'mic phase',v['mic_transfer']['tones'])
