"""Compare before/ANC-tail/after windows and preserve acceptance evidence."""
from pathlib import Path
import json
import numpy as np
from scipy.io import wavfile
from scipy.signal import welch
P=Path(__file__).resolve().parent
s=json.loads((P/'summary.json').read_text());out=[]
for t in s['trials']:
    fs,e=wavfile.read(P/(t['name']+'_right.wav'));e=e.astype(float)/2**31
    a,b=int(t['markers']['anc_first_frame']),int(t['markers']['anc_last_frame'])
    windows={'before':e[a-60000:a-12000],'anc_tail':e[b-48000:b],'after':e[b+12000:b+60000]}
    stats={}
    for name,v in windows.items():
        assert len(v)==48000
        f,p=welch(v,fs,nperseg=fs)
        stats[name]=dict(rms=float(np.std(v)),tone_rms=float(np.sqrt(p[abs(f-t['frequency_hz'])<=5].sum())))
    db=lambda x,y:float(20*np.log10(x/y))
    r=dict(hz=t['frequency_hz'],stats=stats,
           tone_reduction_db=db(stats['before']['tone_rms'],stats['anc_tail']['tone_rms']),
           rms_reduction_db=db(stats['before']['rms'],stats['anc_tail']['rms']),
           off_recovery_db=db(stats['after']['tone_rms'],stats['before']['tone_rms']),
           tone_reduction_vs_after_db=db(stats['after']['tone_rms'],stats['anc_tail']['tone_rms']),
           guard=int(t['markers']['engine_guard_trip']),dac_peak_q23=int(t['markers']['engine_guard_physical_dac_peak']),
           raw_clipped={k:v['clipped'] for k,v in t['channels'].items()})
    assert r['guard']==0 and all(v==0 for v in r['raw_clipped'].values())
    assert '75%' in t['host_volume_during'] and r['tone_reduction_db']>10 and abs(r['off_recovery_db'])<1
    out.append(r)
(P/'analysis.json').write_text(json.dumps(out,indent=2)+'\n')
print(json.dumps(out,indent=2))
