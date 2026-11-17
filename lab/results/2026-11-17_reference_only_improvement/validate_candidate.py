"""Independent checks of artifact binding, data splits and candidate gates."""
from pathlib import Path
import json,hashlib
import numpy as np
from scipy.io import loadmat,wavfile
from scipy.signal import fftconvolve
P=Path(__file__).resolve().parent;R=P.parents[2]
read=lambda f:json.loads((P/f).read_text())
m=read('candidate_manifest.json');report=read('comparison.json');split=read('split.json');hashes=read('input_hashes.json')
assert hashlib.sha256((P/'candidate.hex').read_bytes()).hexdigest()==m['coefficient_sha256']
assert hashlib.sha256((P/'split.json').read_bytes()).hexdigest()==hashes['split_sha256']
assert hashlib.sha256((R/split['paths_file']).read_bytes()).hexdigest()==hashes['paths_sha256']
assert not ({r['group'] for r in split['records'] if r['role']=='fit'} & {r['group'] for r in split['records'] if r['role']=='selection'})
for r,h in zip(split['records'],hashes['records']):
 assert r['name']==h['name']
 for side in ('left','right'):assert hashlib.sha256((R/r[side]).read_bytes()).hexdigest()==h[side+'_sha256']
c=np.array([int(v,16) for v in (P/'candidate.hex').read_text().split()],dtype=np.int64);c=np.where(c>=2**23,c-2**24,c);assert len(c)==256 and np.all(abs(c)<=2**23)
w=c/2**m['coefficient_fraction'];paths=loadmat(R/split['paths_file'],squeeze_me=True)
bounds=[]
for name in ('delay_reference','delay_reference_repeat','reference_average'):
 h=np.convolve(w,np.r_[0,paths[name]]);v=float(np.max(abs(np.fft.fft(h,16384)))+np.pi/16384*np.sum(np.arange(len(h))*abs(h)));dense=float(max(abs(np.fft.rfft(h,1048576))));assert dense<=v+1e-12;bounds.append(v)
assert max(bounds)<=.35
peaks=[]
for r in split['records']:
 if r['role']!='fit':continue
 fs,x=wavfile.read(R/r['left']);assert fs==24000;x=x[r['start_seconds']*fs:r['stop_seconds']*fs].astype(float)/2**31
 peaks.append(float(max(abs(fftconvolve(x,w)[:len(x)]))))
assert max(peaks)<=.0035
pol=split['selection_policy'];base=report['candidates'][0];eligible=[]
for i,row in enumerate(report['candidates'][1:],start=2):
 values=lambda r,k:np.array([v[k] for v in r['selection']])
 delta=values(row,'band_db')-values(base,'band_db');overall=values(row,'overall_db')-values(base,'overall_db');outside=values(row,'outband_db')-values(base,'outband_db');stats=np.array([v['stats'] for v in row['selection']])
 ok=row['solver']['exitflag']>0 and row['solver']['certificate_pass'] and row['feedback_bound']<=.35 and np.all(values(row,'peak_dac')<=.0035) and not np.any(stats[:,[0,1,2,6]]) and delta.mean()>=pol['mean_band_improvement_db'] and np.all(delta>=pol['minimum_per_record_band_improvement_db']) and np.all(overall>=-pol['max_overall_regression_db']) and np.all(outside>=-pol['max_outband_regression_db'])
 assert bool(ok)==row['eligible']
 if ok:eligible.append(i)
assert m['selection_gate_pass']==bool(eligible)
assert not m['deployment_allowed'] and not m['hardware_acoustically_accepted']
result={'pass':True,'checks':['input hashes','disjoint source groups','coefficient hash and format','independent continuous feedback bound','dense frequency crosscheck','quantized training peak','independent selection gate evaluation','no promotion without acceptance'],'feedback_bounds':bounds,'training_peak_dac':max(peaks),'eligible_candidates':eligible}
(P/'artifact_validation.json').write_text(json.dumps(result,indent=2)+'\n');print(json.dumps(result,indent=2))
