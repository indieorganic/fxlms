import paramiko,re,shlex,wave,math,struct,json,time
from pathlib import Path
repo=Path('/data/github/fxlms');out=Path(__file__).resolve().parent
pw=re.search(r'`ubuntu`/`([^`]+)`',(repo/'AGENTS.md').read_text()).group(1)
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.1.138',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)
def run(cmd,name,root=False):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd) if root else cmd,timeout=50)
 if root:i.write(pw+'\n');i.flush()
 txt=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();(out/(name+'.log')).write_text(txt);print(name,txt,flush=True)
 if rc:raise RuntimeError((name,rc))
 return txt
names=run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done','path_uio')
devices={line.split(maxsplit=1)[1]:'/dev/'+line.split('/')[4] for line in names.splitlines()}
flags=' -r '+devices['kr260_axil_regs']+' -u '+devices['dma']
tool='/home/ubuntu/kr260_axil_dma/rec2_test/kr260_anc_tool'
assert 'record_caps=0x52454332' in run(tool+' status'+flags,'path_status_before',True)
remote='/home/ubuntu/kr260_axil_dma/path_measure_'+time.strftime('%Y%m%d_%H%M%S');run('mkdir '+remote,'path_mkdir')
# 2 seconds silence, 4 seconds tone at 1/16 peak, 2 seconds silence.
fs=24000;amp=.0625
with wave.open(str(out/'path_probe.wav'),'wb') as w:
 w.setnchannels(2);w.setsampwidth(3);w.setframerate(fs);data=bytearray()
 for n in range(8*fs):
  t=n/fs;v=0
  if 2<=t<6:
   fade=min(1,(t-2)/.05,(6-t)/.05);v=round(8388607*amp*fade*math.sin(2*math.pi*440*t))
  b=v.to_bytes(3,'little',signed=True);data.extend(b+b)
 w.writeframes(data)
s=c.open_sftp();s.put(str(out/'path_probe.wav'),remote+'/probe.wav')
try:
 run(tool+' wav-loopback -i '+remote+'/probe.wav -o '+remote+'/path -B 24'+flags,'path_capture',True)
 status=run(tool+' status'+flags,'path_status_after',True);assert 'wav_record_ovf=0' in status
 for side in ('left','right'):s.get(remote+'/path_'+side,str(out/('path_'+side+'.wav')))
finally:s.close();c.close()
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
