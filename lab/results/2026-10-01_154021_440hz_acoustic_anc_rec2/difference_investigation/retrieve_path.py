import paramiko,re,shlex,wave,math,struct,json,time
from pathlib import Path
repo=Path('/data/github/fxlms');out=Path(__file__).resolve().parent
pw=re.search(r'`ubuntu`/`([^`]+)`',(repo/'AGENTS.md').read_text()).group(1)
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.1.138',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)

remote='/home/ubuntu/kr260_axil_dma/path_measure_20261001_155613'
fs=24000;amp=.0625
s=c.open_sftp()
for side in ('left','right'):s.get(remote+'/path_'+side,str(out/('path_'+side+'.wav')))
s.close();c.close()
report={'board':'192.168.1.138','remote':remote,'dac_peak_fraction':amp,'frequency_hz':440,'note':'Raw ADC capture; ANC disabled. WAV playback bypasses ANC gain stage. Nominal windows allow 20ms record lead plus acoustic delay. Absolute phase not calibrated.'}
for side in ('left','right'):
 with wave.open(str(out/('path_'+side+'.wav')),'rb') as w:raw=w.readframes(w.getnframes());assert w.getframerate()==fs and w.getsampwidth()==3
 vals=[int.from_bytes(raw[k:k+3],'little',signed=True)/8388608 for k in range(0,len(raw),3)]
 ch={'clipped_samples':sum(v>=8388607/8388608 or v<=-1 for v in vals),'peak':max(map(abs,vals))}
 for label,(a,b) in {'off':(1,2),'on1':(3,4),'on2':(4,5),'post':(7,8)}.items():
  v=vals[a*fs:b*fs];N=len(v);z=sum(value*complex(math.cos(2*math.pi*440*i/fs),-math.sin(2*math.pi*440*i/fs)) for i,value in enumerate(v))
  ch[label]={'tone_amplitude':2*abs(z)/N,'rms':math.sqrt(sum(k*k for k in v)/N)}
 ch['physical_gain']=ch['on2']['tone_amplitude']/amp
 ch['effective_id_gain_at_half_err_quarter_output']=ch['physical_gain']*.5*.25
 report[side]=ch
(out/'path_measurement.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report,indent=2),flush=True)
