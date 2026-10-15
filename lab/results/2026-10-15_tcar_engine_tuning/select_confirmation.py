from pathlib import Path
import json
P=Path(__file__).resolve().parent
r=json.loads((P/'acoustic/summary.json').read_text())
assert r['complete'] and len(r['trials'])==5
assert all(t['valid'] for t in r['trials'])
eligible=[t for t in r['trials'] if t['mu']!=24576 and t['matched_reduction_db']['high']>=-1]
best=max(eligible,key=lambda t:t['matched_reduction_db']['injected'])
plan=json.loads((P/'acoustic/plan.json').read_text());assert len(plan)==5
for rep,order in ((1,(24576,best['mu'])),(2,(best['mu'],24576))):
 for mu in order:plan.append(dict(name=f'confirm_r{rep}_mu{mu}',phase='confirm',stimulus='tcar_validation',mu=mu,repetition=rep))
(P/'acoustic/plan.json').write_text(json.dumps(plan,indent=2)+'\n')
selection=dict(candidate_mu=best['mu'],default_mu=24576,criterion='Highest screening 180–1000 Hz matched reduction among valid non-default candidates with <=1 dB high-frequency growth',candidate_screen_score=best['matched_reduction_db'],confirmation='TCAR 45–90 s held-out; 2 trials each in reversed order; same source scale/gains/SHAT/guards',promotion_criterion='Candidate median 180–1000 Hz benefit over default >=0.5 dB, positive paired improvement in both reversed-order repetitions, no guard/clipping failures, and no >1 dB high-frequency growth; otherwise retain 24576')
(P/'selection.json').write_text(json.dumps(selection,indent=2)+'\n');print(selection)
