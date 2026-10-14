"""Analyze equal windows, including injected noise excluding the tone bands."""
from pathlib import Path
import os,json
os.environ.setdefault('MPLCONFIGDIR','/tmp/fxlms-mpl')
import numpy as np
from scipy.io import wavfile
from scipy.signal import welch
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
P=Path(__file__).resolve().parent
s=json.loads((P/'summary.json').read_text());t=s['trials'][0]
if not t.get('valid_transport'):raise SystemExit('No valid capture: inspect summary/guard logs')
m=t['markers'];a,b=int(m['anc_first_frame']),int(m['anc_last_frame'])
fs,x=wavfile.read(P/'noise2_engine_left.wav');fs2,e=wavfile.read(P/'noise2_engine_right.wav');assert fs==fs2==24000
x=x.astype(float)/2**31;e=e.astype(float)/2**31
ranges={'before':(a-60000,a-12000),'early':(a+24000,a+72000),'middle':(a+11*fs,a+13*fs),'late':(b-48000,b),'after':(b+12000,b+60000)}
psds={};stats={}
for name,(i,j) in ranges.items():
    stats[name]={}
    for channel,v in [('reference',x[i:j]),('error',e[i:j])]:
        assert len(v)==48000
        f,p=welch(v,fs,nperseg=fs)
        if channel=='error':psds[name]=p
        bands={'injected_180_1000':(f>=180)&(f<=1000),'high_4000_12000':(f>=4000)&(f<=12000),'all_20_12000':f>=20}
        tones=np.zeros(f.shape,dtype=bool)
        for hz in [300,440,600]:
            bands[str(hz)+'hz']=abs(f-hz)<=5;tones|=bands[str(hz)+'hz']
        bands['injected_without_tones']=bands['injected_180_1000']&~tones
        stats[name][channel]={'ac_rms':float(np.std(v)),**{k:float(np.sqrt(p[mask].sum())) for k,mask in bands.items()}}
db=lambda before,after:float(20*np.log10(max(before,1e-20)/max(after,1e-20)))
reduction={name:{k:db(stats['before']['error'][k],v) for k,v in stats[name]['error'].items()} for name in ranges if name!='before'}
report={'valid_anc':t['valid_anc'],'windows_frames':ranges,'window_stats':stats,'error_reduction_db':reduction,'reference_late_change_db':{k:-db(stats['before']['reference'][k],v) for k,v in stats['late']['reference'].items()},'guard':t['guard'],'hardware_guard_trip':int(m['engine_guard_trip']),'clipped':{k:v['clipped'] for k,v in t['channels'].items()},'note':'Positive reduction means less error; tone and non-tone bands are separate. One noise pattern, not universal broadband acceptance.'}
(P/'analysis.json').write_text(json.dumps(report,indent=2)+'\n')
fig,ax=plt.subplots(3,1,figsize=(11,12))
n=fs//10;v=e[:len(e)//n*n].reshape(-1,n);rms=np.std(v,axis=1)
ax[0].plot((np.arange(len(rms))+.5)*.1,20*np.log10(np.maximum(rms,1e-9)))
ax[0].axvspan(a/fs,b/fs,color='green',alpha=.15,label='ANC interval');ax[0].set(xlabel='Time (s)',ylabel='Error AC RMS (dBFS)',title='FXE2 noise2 test'+('' if t['valid_anc'] else ' — INVALID: guard/clipping'));ax[0].legend();ax[0].grid()
for name in ['before','late','after']:ax[1].plot(f,10*np.log10(psds[name]+1e-20),label=name)
ax[1].set(xlabel='Frequency (Hz)',ylabel='Error PSD (dBFS/Hz)',xscale='log',xlim=(20,12000));ax[1].legend();ax[1].grid()
keys=['ac_rms','300hz','440hz','600hz','injected_180_1000','injected_without_tones','high_4000_12000']
labels=['All RMS','300 Hz','440 Hz','600 Hz','180–1000 Hz','Band excluding tones','4–12 kHz']
values=[reduction['late'][k] for k in keys]
ax[2].bar(np.arange(len(keys)),values,color=['tab:green' if v>0 else 'tab:red' for v in values]);ax[2].axhline(0,color='black');ax[2].set_xticks(np.arange(len(keys)),labels,rotation=15,ha='right');ax[2].set(ylabel='Late error reduction (dB)');ax[2].grid(axis='y');ax[2].set_ylim(min(values)-1.2,max(values)+1.5)
for i,v in enumerate(values):ax[2].text(i,v+(0.3 if v>0 else -.3),f'{v:+.2f}',ha='center',va='bottom' if v>0 else 'top')
fig.tight_layout();fig.savefig(P/'noise_result.png',dpi=150)
print(json.dumps({'valid_anc':report['valid_anc'],'late_reduction_db':reduction['late'],'after_reduction_db':reduction['after'],'reference_late_change_db':report['reference_late_change_db']},indent=2))
