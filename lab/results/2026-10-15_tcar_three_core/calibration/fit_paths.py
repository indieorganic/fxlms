"""Prepare the measured-path calibration contract and run the constrained fitter."""
from pathlib import Path
import sys,json,subprocess,numpy as np
P=Path(__file__).resolve().parent;ROOT=P.parents[3]
sys.path.insert(0,str(ROOT/'lab/scripts/host_scripts'))
from anc_calibration import read_hex,pcm,Q
c=json.loads((ROOT/'lab/scripts/host_scripts/aurras_calibration.example.json').read_text())
for key,name in [('train_ref','train_left.wav'),('train_err','train_right.wav'),('validation_ref','validation_left.wav'),('validation_err','validation_right.wav'),('shat_file','error_shat.hex')]:c[key]=str(P/name)
c['feedback_fir']=(read_hex(P/'reference_shat.hex')/Q/(c['id_gain']*c['id_err_gain'])).tolist()
c['feedback_measurement']='reference_shat.hex: fresh --id-reference, controller probe to raw reference, ID DAC +0.03125 and error gain 0.5; linear estimate, no independent gain validation'
c['reference_peak_bound']=min(.8,1.25*max(abs(pcm(P/'train_left.wav')).max(),abs(pcm(P/'validation_left.wav')).max()))
(P/'calibration.json').write_text(json.dumps(c,indent=2)+'\n')
print('feedback_l1',sum(abs(np.asarray(c['feedback_fir']))),'reference_bound',c['reference_peak_bound'],flush=True)
for taps in (128,750):
 with (P/f'fit_{taps}.txt').open('w') as log:
  r=subprocess.run(['/usr/bin/python3',str(ROOT/'lab/scripts/host_scripts/anc_calibration.py'),str(P/'calibration.json'),str(P/f'aurras_{taps}.hex'),'--taps',str(taps)],stdout=log,stderr=subprocess.STDOUT)
 print('FIT',taps,'exit',r.returncode,flush=True)
