"""Model-only objective/mu/path perturbation matrix. No hardware changes."""
import json,re,subprocess,tempfile
from pathlib import Path
ROOT=Path(__file__).resolve().parents[4]
FPGA=ROOT/'kr260_dma/fpga'
OUT=ROOT/'lab/results/2026-10-14_shared_anc'
scenarios=['nominal','half_path_gain','double_path_gain','reversed_path','delay_2','delay_8','fractional_delay_half','reference_feedback','source_burst','weak_reference','path_echo','tight_limiter']
rows=[]
with tempfile.TemporaryDirectory(prefix='engine-objectives-') as tmp:
 for objective in (0,1,2):
  cfg=FPGA/'sim/results'/('engine_q24'+(f'_objective{objective}' if objective else ''))
  for mu in (4096,12288,24576):
   work=Path(tmp)/f'{objective}_{mu}';work.mkdir()
   h=(cfg/'anc_core.h').read_text();h=re.sub(r'(#define\s+ANC_MU_Q15\s+)\d+',lambda m:m[1]+str(mu),h)
   (work/'anc_core.h').write_text(h);(work/'anc_core.c').write_bytes((cfg/'anc_core.c').read_bytes())
   subprocess.run(['gcc','-O3','-fwrapv','-I'+str(work),str(Path(__file__).with_suffix('.c')),str(work/'anc_core.c'),'-lm','-o',str(work/'run')],check=True)
   for scenario,name in enumerate(scenarios):
    r=json.loads(subprocess.check_output([str(work/'run'),str(ROOT/'lab/results/2026-10-14_anc_engine2_noise/fresh_id_shat.hex'),str(scenario),'96000'],text=True))
    r.update(objective=objective,scenario_name=name);rows.append(r)
   print('MODELED',objective,mu,flush=True)
   (OUT/'objective_robustness.json').write_text(json.dumps(dict(model_only=True,limitations='Synthetic primary delay 60 samples, measured SHAT scaled 0.5 as both nominal plant and estimator; 4 s runs, final 2 s metric. No independent plant measurement or hardware guard in this model; not acoustic acceptance. Feedback is synthetic. Output limiter is represented. Filters/mu remain experimental.',runs=rows),indent=2)+'\n')
