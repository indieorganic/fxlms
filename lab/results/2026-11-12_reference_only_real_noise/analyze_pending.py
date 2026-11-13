"""Analyze completed capture pairs without accessing or controlling the board."""
from pathlib import Path
import subprocess
P=Path(__file__).resolve().parent
for ready in sorted(P.glob('*.ready')):
 name=ready.stem
 if not all((P/(name+'_analysis')/f).exists() for f in ('alignment.json','transactions.txt','transaction_frames.txt','inputs.mat')):
  with (P/(name+'_analysis.log')).open('w') as log:
   subprocess.run(['/usr/bin/python3',str(P/'prepare_comparison.py'),name],stdout=log,stderr=subprocess.STDOUT,check=True)
  print('ANALYZED',name,flush=True)
subprocess.run(['/usr/bin/python3',str(P/'analyze_results.py')],check=True)
