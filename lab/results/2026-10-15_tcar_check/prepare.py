"""Extract the first complete WAV from a streaming ZIP, verifying its ZIP CRC.
The download starts at byte zero; no assumption about channel ordering is made.
"""
from pathlib import Path
import struct,zlib,hashlib,json,io
import numpy as np
from scipy.io import wavfile
from scipy.signal import resample_poly,welch
P=Path(__file__).resolve().parent
with (P/'source/TCAR_48k.first_member.zip.part').open('rb') as f:
 while True:
  h=struct.unpack('<4s5H3I2H',f.read(30));assert h[0]==b'PK\x03\x04' and h[2]==0
  name=f.read(h[-2]).decode();f.read(h[-1]);payload=f.read(h[7])
  assert len(payload)==h[7], 'Download has not finished the first audio member yet'
  if not name.endswith('.wav'):continue
  raw=zlib.decompress(payload,-15) if h[3]==8 else payload
  assert len(raw)==h[8] and zlib.crc32(raw)==h[6]
  break
(P/'source'/Path(name).name).write_bytes(raw)
fs,x=wavfile.read(io.BytesIO(raw));assert fs==48000 and x.ndim==1
x=x.astype(float)/2**(x.dtype.itemsize*8-1)
y=resample_poly(x,1,2)
# Use first complete 45 seconds; no EQ, bandpass, compression or AGC.
y=y[:45*24000];y-=np.mean(y);scale=.06/np.max(abs(y));y*=scale
fade=np.minimum(1,np.minimum(np.arange(len(y))/1200,(len(y)-1-np.arange(len(y)))/1200));y*=fade
wavfile.write(P/'source.wav',24000,np.rint(y*32767).astype(np.int16))
f,ps=welch(y,24000,nperseg=24000)
r=dict(dataset='DEMAND',authors=['Joachim Thiemann','Nobutaka Ito','Emmanuel Vincent'],url='https://zenodo.org/records/1227121',download_url='https://zenodo.org/records/1227121/files/TCAR_48k.zip?download=1',license='CC BY-SA 3.0',license_url='https://creativecommons.org/licenses/by-sa/3.0/',member=name,member_crc32=f'{h[6]:08x}',member_sha256=hashlib.sha256(raw).hexdigest(),source_rate=fs,source_seconds=len(x)/fs,prepared_rate=24000,excerpt_seconds=[0,45],processing='48k to 24k polyphase resampling; mean removal; constant scaling to 6% peak; 50 ms fades',scale=scale,rms=float(np.std(y)),peak=float(abs(y).max()),band_180_1000_energy_fraction=float(ps[(f>=180)&(f<=1000)].sum()/ps.sum()),prepared_sha256=hashlib.sha256((P/'source.wav').read_bytes()).hexdigest())
(P/'source/provenance.json').write_text(json.dumps(r,indent=2)+'\n');print(json.dumps(r,indent=2))
