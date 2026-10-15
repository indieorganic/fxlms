from pathlib import Path
import json,hashlib
import numpy as np
from scipy.io import wavfile
from scipy.signal import butter,sosfiltfilt,resample_poly
P=Path(__file__).resolve().parent
source=P.parent/'2026-10-15_tcar_check/source/ch08.wav'
fs,x=wavfile.read(source);sos=butter(6,[180,1000],btype='bandpass',fs=24000,output='sos')
def process(v):
 y=sosfiltfilt(sos,resample_poly(v.astype(float),1,2));return y-y.mean()
train=process(x[:45*fs]);factor=.06/abs(train).max()
y=process(x[45*fs:90*fs])*factor
fade=np.minimum(1,np.minimum(np.arange(len(y))/1200,(len(y)-1-np.arange(len(y)))/1200));y*=fade
assert abs(y).max()<.1
wavfile.write(P/'acoustic/tcar_validation.wav',24000,np.rint(y*32767).astype(np.int16))
r=dict(dataset='DEMAND TCAR/ch08.wav',authors='Joachim Thiemann, Nobutaka Ito, Emmanuel Vincent',url='https://zenodo.org/records/1227121',license='CC BY-SA 3.0',license_url='https://creativecommons.org/licenses/by-sa/3.0/',source_sha256=hashlib.sha256(source.read_bytes()).hexdigest(),excerpt_seconds=[45,90],processing='24 kHz mono resampling; sixth-order 180-1000 Hz Butterworth forward/backward filter; mean removal; identical constant amplitude scale to screening excerpt; 50 ms fades',peak=float(abs(y).max()),rms=float(np.std(y)),scale=factor,sha256=hashlib.sha256((P/'acoustic/tcar_validation.wav').read_bytes()).hexdigest())
(P/'validation_provenance.json').write_text(json.dumps(r,indent=2)+'\n');print(r)
