from pathlib import Path
import json,hashlib
import numpy as np
from scipy.io import wavfile
from scipy.signal import butter,sosfiltfilt,resample_poly
P=Path(__file__).resolve().parent
fs,x=wavfile.read(P.parent/'source/ch08.wav')
y=resample_poly(x[:45*fs].astype(float),1,2)
y=sosfiltfilt(butter(6,[180,1000],btype='bandpass',fs=24000,output='sos'),y)
y-=y.mean();y*=.06/abs(y).max()
y*=np.minimum(1,np.minimum(np.arange(len(y))/1200,(len(y)-1-np.arange(len(y)))/1200))
wavfile.write(P/'source.wav',24000,np.rint(y*32767).astype(np.int16))
(P/'provenance.json').write_text(json.dumps(dict(parent='../source/provenance.json',processing='First 45 s, resample 48 to 24 kHz, sixth-order Butterworth 180-1000 Hz forward/backward bandpass, DC removal, constant 6% peak normalization, 50 ms fades',rms=float(np.std(y)),peak=float(abs(y).max()),sha256=hashlib.sha256((P/'source.wav').read_bytes()).hexdigest(),license='CC BY-SA 3.0'),indent=2)+'\n')
