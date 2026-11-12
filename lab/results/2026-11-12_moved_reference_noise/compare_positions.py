"""Summarize prior/current recordings without changing either experiment."""
from pathlib import Path
import json
import hashlib
import numpy as np
from scipy.io import wavfile
from scipy import signal

p=Path(__file__).resolve().parent
old=p.parent/'2026-11-12_fresh_noise_experiment'
out={}
for name,base in [('previous',old),('moved_reference',p)]:
    c=json.loads((base/'causality.json').read_text())
    a=json.loads((base/'algorithm_comparison.json').read_text())
    out[name]={
        'reference_error_correlation_peak_lag_samples':c['cross_correlation_peak_lag_samples'],
        'peak_normalized_correlation':c['peak_normalized_correlation'],
        'secondary_peak_plus_schedule_samples':c['secondary_impulse_peak_plus_schedule_samples'],
        'coherence':c['coherence'],
        'prediction_by_delay':{str(r['reference_delay_samples']):r['validation_prediction_reduction'] for r in c['held_out_prediction']},
        'plant_aware_controller':c['plant_aware_controller'],
        'selected_normalized_mu':a['selected_normalized_mu'],
        'validation_algorithms':[r for r in a['results'] if r['dataset']=='validation'],
        'replay':a['recorded_replay'],
    }
    levels={}
    for side in ('left','right'):
        fs,x=wavfile.read(base/('validation_off_'+side+'.wav'))
        v=x.astype(float)/2**31
        b=signal.sosfiltfilt(signal.butter(3,[180,1000],btype='bandpass',fs=fs,output='sos'),v)
        levels[side]={'overall_rms_fs':float(np.std(v[4*fs:28*fs])),
                      'band180_1000_rms_fs':float(np.std(b[4*fs:28*fs])),
                      'peak_fs':float(np.max(np.abs(v)))}
    out[name]['raw_mic_levels']=levels
checks={}
for name in ('train','validation'):
    fs,x=wavfile.read(p/(name+'_stimulus.wav'));v=x.astype(float);v-=v.mean();block=fs//2
    hashes=[hashlib.sha256(x[i:i+block].tobytes()).hexdigest() for i in range(0,len(x),block)]
    checks[name]={'same_stimulus_as_previous':hashlib.sha256((p/(name+'_stimulus.wav')).read_bytes()).digest()==hashlib.sha256((old/(name+'_stimulus.wav')).read_bytes()).digest(),
                  'half_second_blocks':len(hashes),'unique_half_second_blocks':len(set(hashes)),
                  'normalized_autocorrelation':{str(t):float(np.corrcoef(v[int(t*fs):],v[:-int(t*fs)])[0,1]) for t in (.5,1,2)}}
(p/'nonrepetition.json').write_text(json.dumps(checks,indent=2)+'\n')
(p/'position_comparison.json').write_text(json.dumps(out,indent=2)+'\n')
print(json.dumps(out,indent=2))
