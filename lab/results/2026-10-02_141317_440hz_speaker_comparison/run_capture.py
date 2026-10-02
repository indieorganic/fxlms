import paramiko,re,shlex,wave,math,struct,json,time
from pathlib import Path
repo=Path('/data/github/fxlms');out=repo/'lab/results'/(time.strftime('%Y-%m-%d_%H%M%S')+'_440hz_speaker_comparison');out.mkdir()
(out/'run_capture.py').write_text(Path(__file__).read_text());print('OUTPUT',out,flush=True)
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
flags=' -r '+devices['kr260_axil_regs']+' -u '+devices['dma']+' --ref-gain 0.5 --err-gain 0.5'
tool='/home/ubuntu/kr260_axil_dma/rec2_test/kr260_anc_tool'
assert 'record_caps=0x52454332' in run(tool+' status'+flags,'path_status_before',True)
remote='/home/ubuntu/kr260_axil_dma/path_measure_'+time.strftime('%Y%m%d_%H%M%S');run('mkdir '+remote,'path_mkdir')
# 10 seconds tone; fits the 4 MiB DMA buffer used by wav-loopback.
fs=24000;amp=.06
with wave.open(str(out/'path_probe.wav'),'wb') as w:
 w.setnchannels(2);w.setsampwidth(3);w.setframerate(fs);data=bytearray()
 for n in range(10*fs):
  t=n/fs;v=0
  if 0<=t<10:
   fade=min(1,t/.05,(10-t)/.05);v=round(8388607*amp*fade*math.sin(2*math.pi*440*t))
  b=v.to_bytes(3,'little',signed=True);data.extend(b+b)
 w.writeframes(data)
s=c.open_sftp();s.put(str(out/'path_probe.wav'),remote+'/probe.wav')
try:
 run(tool+' wav-loopback -i '+remote+'/probe.wav -o '+remote+'/path -B 24'+flags,'path_capture',True)
 status=run(tool+' status'+flags,'path_status_after',True);assert 'wav_record_ovf=0' in status
 for side in ('left','right'):s.get(remote+'/path_'+side,str(out/('path_'+side+'.wav')))
finally:s.close();c.close()
import statistics
host=repo/'lab/results/2026-10-02_140728_440hz_real_mics'
report={'board':'192.168.1.138','remote':remote,'dac_peak_fraction':amp,'frequency_hz':440,'tx_duration_s':10,'host_capture':str(host),'comparison_windows_seconds':[2,8],'note':'ANC adaptation disabled; host playback off during I2S test. WAV output bypasses ANC gain. Compare raw ADC and one-second tone amplitudes; absolute phase is not aligned.','playback_underflow_flag': 'wav_playback_udf=1' in status,'channels':{}}
for side,name in [('left','ref_mic'),('right','err_mic')]:
 ch={}
 for source,file in [('i2s',out/('path_'+side+'.wav')),('host',host/(name+'.wav'))]:
  with wave.open(str(file),'rb') as w:
   fs=w.getframerate();assert fs==24000 and w.getsampwidth()==3 and w.getnchannels()==1
   raw=w.readframes(w.getnframes())
  vals=[int.from_bytes(raw[k:k+3],'little',signed=True)/8388608 for k in range(0,len(raw),3)]
  seg=vals[2*fs:8*fs];peak=max(map(abs,seg));rms=math.sqrt(sum(v*v for v in seg)/len(seg));windows=[]
  for sec in range(2,8):
   v=vals[sec*fs:(sec+1)*fs];z=sum(value*complex(math.cos(2*math.pi*440*i/fs),-math.sin(2*math.pi*440*i/fs)) for i,value in enumerate(v))
   windows.append(2*abs(z)/len(v))
  a=statistics.median(windows)
  ch[source]={'peak_fraction_2_to_8s':peak,'peak_dbfs_2_to_8s':20*math.log10(peak),'rms_dbfs_2_to_8s':20*math.log10(rms),'tone_amplitude_fraction':a,'tone_amplitude_dbfs':20*math.log10(a),'tone_amplitude_each_second':windows,'clipped_samples_whole_capture':sum(v>=8388607/8388608 or v<=-1 for v in vals),'whole_capture_peak_fraction':max(map(abs,vals))}
 ch['i2s_minus_host_tone_db']=20*math.log10(ch['i2s']['tone_amplitude_fraction']/ch['host']['tone_amplitude_fraction'])
 ch['required_dac_peak_fraction_linear_estimate']=amp*ch['host']['tone_amplitude_fraction']/ch['i2s']['tone_amplitude_fraction']
 report['channels'][name]=ch
err=report['channels']['err_mic'];report['required_controller_peak_at_quarter_output_gain_linear_estimate']=err['required_dac_peak_fraction_linear_estimate']/.25
(out/'comparison.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report,indent=2),flush=True)
print('COMPARISON_COMPLETE',out,flush=True)
