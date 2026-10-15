"""Sequential guarded trials, with unconditional baseline restoration."""
from pathlib import Path
import subprocess,json,sys
P=Path(__file__).resolve().parent
assert not (P/'experiment.json').exists(), 'Preserve prior experiment'
r=dict(completed=[],restored=False);code=0
try:
 subprocess.run(['/usr/bin/python3',str(P/'switch_app.py'),'1'],check=True)
 for i,mu in enumerate((256,512,1024,2048)):
  args=['/usr/bin/python3',str(P/'acoustic/run_mu.py'),'--job',f'mu{mu}']
  if i:args+=['--resume']
  subprocess.run(args,check=True);r['completed'].append(mu)
 r['all_trials_completed']=True
except Exception as e:
 r['stopped_reason']=str(e);code=1
finally:
 try:
  subprocess.run(['/usr/bin/python3',str(P/'switch_app.py'),'0'],check=True);r['restored']=True
 except Exception as e:r['restore_error']=str(e);code=1
 (P/'experiment.json').write_text(json.dumps(r,indent=2)+'\n')
sys.exit(code)
