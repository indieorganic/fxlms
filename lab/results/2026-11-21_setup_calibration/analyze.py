from pathlib import Path
import json,math,os
os.environ.setdefault('MPLCONFIGDIR','/tmp/claude-1000/setup-calibration-mpl')
import numpy as np
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from scipy.io import wavfile
from scipy.signal import welch
P=Path(__file__).resolve().parent;r=json.loads((P/'results.json').read_text());assert r['complete']
c=r['captures'];rows=[]
for name,m in c.items():
 row={'name':name}
 for side in ('left','right'):
  v=m[side]['settled'];q=c['quiet_before'][side]['settled'];key='tone440_rms_fs' if name.startswith('host_tone') else 'band180_1000_rms_fs'
  row[side]={'settled_peak_fs':v['peak_fs'],'settled_ac_rms_fs':v['ac_rms_fs'],'all_capture_peak_fs':m[side]['peak_fs'],'clipped_samples':m[side]['clipped_samples'],'level_above_quiet_db':20*math.log10(max(v[key],1e-15)/max(q[key],1e-15)),'metric':key}
 rows.append(row)
t=c['host_tone_50'];ratio=20*math.log10(t['right']['settled']['tone440_rms_fs']/t['left']['settled']['tone440_rms_fs'])
a={'measurements':rows,'error_vs_reference_440hz_db':ratio,'interpretation':'Level-above-quiet is measured total band/tone contrast, not isolated signal-to-noise ratio. ADC recordings are raw; digital gain does not repair analog clipping.','selected_host_volume_percent':r['selected_host_volume_percent'],'configured_digital_gains':r['configured_digital_gains']}
(P/'analysis.json').write_text(json.dumps(a,indent=2)+'\n')
fig,axes=plt.subplots(1,2,figsize=(11,4),constrained_layout=True)
for side,ax in zip(('left','right'),axes):
 for name in ('quiet_before','host_tone_50','host_noise','anc_speaker_131072'):
  if name not in c:continue
  fs,x=wavfile.read(P/(name+'_'+side+'.wav'));x=x.astype(float)/2**31;x=x[4*fs:10*fs] if name.startswith('anc') else x[fs:];f,v=welch(x,fs,nperseg=fs);ax.plot(f,10*np.log10(v+1e-20),label=name)
 ax.set(xlim=(100,1500),xlabel='Frequency (Hz)',ylabel='PSD (dBFS/Hz)',title='Reference mic' if side=='left' else 'Error mic');ax.legend(fontsize=7)
fig.savefig(P/'calibration_spectra.png',dpi=160)
print(json.dumps(a,indent=2))
