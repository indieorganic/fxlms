"""Check review evidence and source hashes; no board access or file mutation outside results."""
import ast
import hashlib
import json
from pathlib import Path
P=Path(__file__).resolve().parent
R=P.parents[2]
D=P.parent/'2026-10-14_three_core_tone_sweep_75pct'
replay=json.loads((P/'replay_review.json').read_text())
names=['sat_out','sat_aux','w_clamps','wd_trips','wd_muted','fxd_pow','x_pow','e_pow','norm_shift','sup_trips','y_pow']
checks=[]
for row in replay['profiles'][0]['runs']:
    m=dict(s.split('=',1) for s in (D/f"{row['frequency_hz']}hz_engine_markers.txt").read_text().splitlines())
    differences={k:[v,int(m['engine_'+k])] for k,v in zip(names,row['telemetry']) if v!=int(m['engine_'+k])}
    delta=row['samples']-int(m['engine_samples'])
    assert not differences and delta==0
    checks.append(dict(frequency_hz=row['frequency_hz'],final_telemetry_differences=differences,sample_count_difference=delta))
assert len(checks)==9
(P/'hardware_replay_comparison.json').write_text(json.dumps(checks,indent=2)+'\n')
assert replay['profiles'][0]['runs'][0]['nonzero_updates']==0
rtl=json.loads((P/'rtl_replay.json').read_text())
assert len(rtl)==2
for row in rtl:
    assert 'ANC_ENGINE_BITEXACT_PASS' in row['rtl_result'] and 'max_cycles=2059' in row['rtl_result']
    assert row['c_model']['samples']==24000
assert rtl[0]['c_model']['nonzero_outputs']==0
assert rtl[1]['c_model']['nonzero_outputs']>0
closed=json.loads((P/'closed_loop.json').read_text())
background=[v for v in closed['runs'] if v['profile']=='q24_recorded_background']
assert len(background)==4
for row in background:
    assert row['model_reduction_db']>0 and not row['plant_limited_samples'] and not row['error_clipped_samples']
    assert row['telemetry'][0]==row['telemetry'][3]==row['telemetry'][9]==0
    assert row['peak_y_q15']<58982/4  # bound used by the actual host DAC guard
for p in P.glob('*.py'):ast.parse(p.read_text())
paths=[R/'kr260_dma/fpga/rtl/anc_engine_core.sv',R/'third_party/anc-engine/anc_core.c',R/'third_party/anc-engine/anc_core.h',D/'fresh_id_shat.hex',P/'anc_engine_q24_prototype.sv',P/'replay.c',P/'review.py',P/'closed_loop.py',P/'rtl_replay.py']
manifest={'checks':['nine-tone final board telemetry and sample counts match C replay','200 Hz Q14 increments all zero','two RTL/C 24000-frame comparisons pass outputs, telemetry and weights at 2059 clocks','four recorded-background models reduce error without modeled clipping/limiting or watchdog/supervisor trips','Python syntax'],
          'source_sha256':{str(p.relative_to(R)):hashlib.sha256(p.read_bytes()).hexdigest() for p in paths},
          'hardware_acceptance':False,'production_rtl_modified':False,'prototype_synthesized':False,
          'limitations':'Model results are not acoustic attenuation. RTL replay covers 1 s at 200 Hz, not a full candidate safety regression.'}
(P/'validation_manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
print('REVIEW_EVIDENCE_PASS')
