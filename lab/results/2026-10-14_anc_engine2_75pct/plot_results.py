"""Plot raw error RMS and spectra; guarded trials are explicitly invalid."""
from pathlib import Path
import json
import numpy as np
from scipy.io import wavfile
from scipy.signal import welch
import os
os.environ.setdefault('MPLCONFIGDIR','/tmp/fxlms-mpl')
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
HERE=Path(__file__).resolve().parent
s=json.loads((HERE/'summary.json').read_text())
trials=[t for t in s['trials'] if t.get('valid_transport')]
fig,axes=plt.subplots(len(trials),2,figsize=(12,4*len(trials)),squeeze=False)
for row,t in enumerate(trials):
    name=t['name'];fs,e=wavfile.read(HERE/(name+'_right.wav'));e=e.astype(float)/2**31
    m=t['markers'];a,b=int(m['anc_first_frame']),int(m['anc_last_frame'])
    n=fs//10;v=e[:len(e)//n*n].reshape(-1,n)
    rms=np.std(v,axis=1);tm=(np.arange(len(rms))+.5)*.1
    ax=axes[row,0];ax.plot(tm,20*np.log10(np.maximum(rms,1e-9)))
    ax.axvspan(a/fs,b/fs,color='green',alpha=.15,label='ANC interval')
    ax.set(xlabel='Time (s)',ylabel='Error AC RMS (dBFS)',title=f"{name}: {'no guard trips' if t['valid_anc'] else 'INVALID: guard/clipping'}")
    ax.grid();ax.legend()
    ax=axes[row,1]
    for label,v in [('Before',e[a-60000:a-12000]),('ANC tail',e[b-48000:b])]:
        f,p=welch(v,fs,nperseg=fs);ax.plot(f,10*np.log10(p+1e-20),label=label)
    ax.set(xlabel='Frequency (Hz)',ylabel='PSD (dBFS/Hz)',xlim=(20,12000),xscale='log',title=f"Tone reduction: {t['tone_reduction_db']:.2f} dB")
    ax.grid();ax.legend()
fig.tight_layout();fig.subplots_adjust(hspace=.4);fig.savefig(HERE/'acoustic_result.png',dpi=160)
