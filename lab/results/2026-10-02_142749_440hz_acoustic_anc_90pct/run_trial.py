import paramiko,re,shlex,time,subprocess,wave,math,struct,json,hashlib
from pathlib import Path
from array import array
repo=Path('/data/github/fxlms'); stamp=time.strftime('%Y-%m-%d_%H%M%S')
out=repo/'lab/results'/ (stamp+'_440hz_acoustic_anc_90pct'); out.mkdir(exist_ok=False)
(out/'run_trial.py').write_text(Path(__file__).read_text())
pw=re.search(r'`ubuntu`/`([^`]+)`',(repo/'AGENTS.md').read_text()).group(1)
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.1.138',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)
def start(cmd,root=False):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd) if root else cmd,timeout=50)
 if root:i.write(pw+'\n');i.flush()
 return o,e
def finish(pair,label):
 o,e=pair; text=o.read().decode()+e.read().decode(); rc=o.channel.recv_exit_status();(out/(label+'.log')).write_text(text); print(label,text,flush=True)
 if rc:
  if label == 'live-record':
   run(tool+' status'+flags,'status_after_failure',True)
   (out/'failure.json').write_text(json.dumps({'board':'192.168.1.138','failed_stage':label,'return_code':rc,'host_tone_hz':440,'host_peak_fraction':.06,'ref_gain':.5,'err_gain':.5,'output_gain_q23':-7549747,'valid_anc_measurement':False},indent=2))
  raise RuntimeError(label+' failed '+str(rc))
 return text
def run(cmd,label,root=False):return finish(start(cmd,root),label)
sink= subprocess.check_output(['pactl','get-default-sink'],text=True).strip()
print('OUTPUT',out,'SINK',sink,flush=True)
(out/'host_sink.txt').write_text(subprocess.check_output(['pactl','list','sinks'],text=True))
names=run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done','uio')
reg=dma=None
for line in names.splitlines():
 path,name=line.split(maxsplit=1);dev='/dev/'+path.split('/')[-2]
 if name=='kr260_axil_regs':reg=dev
 if name in ('dma','axi_dma_0'):dma=dev
assert reg and dma
base='/home/ubuntu/kr260_axil_dma'; remote=base+'/mic_capture_'+stamp
run('mkdir '+shlex.quote(remote),'mkdir')
tool=base+'/rec2_test/kr260_anc_tool';flags=' -r '+reg+' -u '+dma
status=run(tool+' status'+flags,'status_before',True)
assert 'record_caps=0x52454332' in status
assert 'audio_clk_locked=1' in status and 'version=0x46584c31 (ok)' in status
assert 'SELFTEST_PASS' in run(tool+' selftest'+flags,'selftest',True)
gain=7549747
settings=' -g '+str(gain)+' --ref-gain 0.5 --err-gain 0.5'
idlog=run(tool+' identify -t 30 -o '+remote+'/shat.hex'+settings+flags,'identify',True)
peaks=[int(x) for x in re.findall(r'dac_peak_q23=(-?\d+)',idlog)]
faults=[int(x,16) for x in re.findall(r'live_faults=0x([0-9a-fA-F]+)',idlog)]
assert peaks and max(peaks)>0 and faults and not any(faults),'Identification failed peak/fault gate'
s=c.open_sftp();s.get(remote+'/shat.hex',str(out/'shat.hex'))
coefs=[int(x,16) for x in (out/'shat.hex').read_text().split()]
assert len(coefs)==750 and any(coefs),'Invalid identified path'
print('IDENTIFICATION_PASSED',flush=True)
gain=-7549747
settings=' -g '+str(gain)+' --ref-gain 0.5 --err-gain 0.5'
rate=48000
with wave.open(str(out/'host_440hz.wav'),'wb') as w:
 w.setnchannels(2);w.setsampwidth(2);w.setframerate(rate)
 data=bytearray()
 for n in range(rate*30):
  fade=min(1.,n/(rate*.05),(rate*30-1-n)/(rate*.05))
  v=round(32767*.06*fade*math.sin(2*math.pi*440*n/rate));data.extend(struct.pack('<hh',v,v))
 w.writeframes(data)
play=subprocess.Popen(['paplay','--device='+sink,'--volume=65536',str(out/'host_440hz.wav')])
try:
 time.sleep(.5)
 print('ANC_TRIAL_RUNNING',flush=True)
 run(tool+' live-record -t 12 -s '+remote+'/shat.hex -o '+remote+'/anc'+settings+flags,'live-record',True)
 assert play.wait(timeout=40)==0
finally:
 if play.poll() is None:play.terminate();play.wait(timeout=5)
status=run(tool+' status'+flags,'status_after',True)
for src,dst in [('anc_left.wav','ref_mic.wav'),('anc_right.wav','err_mic.wav'),('anc_markers.txt','markers.txt')]:s.get(remote+'/'+src,str(out/dst))
s.close();c.close()
meta=dict(line.split('=',1) for line in (out/'markers.txt').read_text().splitlines())
meta={k:int(v) for k,v in meta.items()};rate=meta['sample_rate'];first=meta['anc_first_frame'];last=meta['anc_last_frame']
assert rate==24000 and 0<first<last<meta['frames']
windows={'off_before':(first-2*rate,first-rate),'on_early':(first+rate,first+2*rate),'on_middle':(first+9*rate,first+10*rate),'on_late':(last-2*rate,last-rate),'off_after':(last+rate,last+2*rate)}
summary={'board':'192.168.1.138','remote_directory':remote,'host_tone_hz':440,'host_peak_fraction':.06,'output_gain_q23':gain,'identification_gain_q23':7549747,'ref_gain':0.5,'err_gain':0.5,'markers':meta,'windows_frames':windows,'channels':{}}
for name in ['ref_mic','err_mic']:
 with wave.open(str(out/(name+'.wav')),'rb') as w:
  assert w.getnchannels()==1 and w.getsampwidth()==3 and w.getframerate()==rate and w.getnframes()==meta['frames']
  raw=w.readframes(w.getnframes())
 vals=array('i',(int.from_bytes(raw[i:i+3],'little',signed=True) for i in range(0,len(raw),3)))
 peaks=max(abs(v) for v in vals);channel={'peak_fraction':peaks/8388608,'clipped_samples':sum(v>=8388607 or v<=-8388608 for v in vals),'windows':{}}
 for label,(a,b) in windows.items():
  assert 0<=a<b<=len(vals)
  seg=vals[a:b];N=len(seg);rms=math.sqrt(sum(v*v for v in seg)/N)/8388608
  real=sum(v*math.cos(2*math.pi*440*i/rate) for i,v in enumerate(seg));imag=sum(v*math.sin(2*math.pi*440*i/rate) for i,v in enumerate(seg))
  channel['windows'][label]={'rms_fraction':rms,'tone_amplitude_fraction':2*math.hypot(real,imag)/N/8388608}
 summary['channels'][name]=channel
err=summary['channels']['err_mic']['windows'];ref=summary['channels']['ref_mic']['windows']
summary['error_tone_reduction_db']=20*math.log10(err['off_before']['tone_amplitude_fraction']/max(1e-12,err['on_late']['tone_amplitude_fraction']))
summary['error_rms_reduction_db']=20*math.log10(err['off_before']['rms_fraction']/max(1e-12,err['on_late']['rms_fraction']))
summary['reference_tone_on_vs_off_db']=20*math.log10(ref['on_late']['tone_amplitude_fraction']/max(1e-12,ref['off_before']['tone_amplitude_fraction']))
summary['error_post_vs_pre_tone_db']=20*math.log10(err['off_after']['tone_amplitude_fraction']/max(1e-12,err['off_before']['tone_amplitude_fraction']))
(out/'summary.json').write_text(json.dumps(summary,indent=2));print(json.dumps(summary,indent=2),flush=True)
assert 'wav_record_ovf=0' in status and 'live_faults=0x0' in status
print('TRIAL_COMPLETE',out,flush=True)
