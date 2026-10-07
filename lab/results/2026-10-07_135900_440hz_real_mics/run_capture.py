import paramiko,re,shlex,time,subprocess,wave,math,struct,json,hashlib
from pathlib import Path
from array import array
repo=Path('/data/github/fxlms'); stamp=time.strftime('%Y-%m-%d_%H%M%S')
out=repo/'lab/results'/ (stamp+'_440hz_real_mics'); out.mkdir(exist_ok=False)
(out/'run_capture.py').write_text(Path(__file__).read_text())
pw=re.search(r'`ubuntu`/`([^`]+)`',(repo/'AGENTS.md').read_text()).group(1)
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.1.138',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)
def start(cmd,root=False):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd) if root else cmd,timeout=50)
 if root:i.write(pw+'\n');i.flush()
 return o,e
def finish(pair,label):
 o,e=pair; text=o.read().decode()+e.read().decode(); rc=o.channel.recv_exit_status();(out/(label+'.log')).write_text(text); print(label,text,flush=True)
 if rc:raise RuntimeError(label+' failed '+str(rc))
 return text
def run(cmd,label,root=False):return finish(start(cmd,root),label)
assert run('hostname','hostname').strip()=='kria'
run('if pgrep -x kr260_anc_tool; then exit 1; fi','idle')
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
tool=base+'/drain_test/kr260_anc_tool';flags=' -r '+reg+' -u '+dma+' --ref-gain 0.5 --err-gain 0.5'
status=run(tool+' status'+flags,'status_before',True)
assert 'record_caps=0x52454332' in status
assert 'audio_clk_locked=1' in status and 'version=0x46584c31 (ok)' in status
assert 'SELFTEST_PASS' in run(tool+' selftest'+flags,'selftest',True)
run('if [ ! -e /dev/udmabuf0 ]; then insmod /home/ubuntu/udmabuf/u-dma-buf.ko udmabuf0=4194304; fi','dma_buffer',True)
prior_mute=subprocess.check_output(['pactl','get-sink-mute',sink],text=True).strip()
subprocess.check_call(['pactl','set-sink-mute',sink,'0'])
rate=48000
with wave.open(str(out/'host_440hz.wav'),'wb') as w:
 w.setnchannels(2);w.setsampwidth(2);w.setframerate(rate)
 block=bytearray()
 for n in range(rate*30):
  fade=min(1.,n/(rate*.05),(rate*30-1-n)/(rate*.05));v=round(32767*.06*fade*math.sin(2*math.pi*440*n/rate));block.extend(struct.pack('<hh',v,v))
 w.writeframes(block)
record_cmd=tool+' record -o '+remote+'/capture.wav -n 720000 -B 24'+flags
record_start=time.time(); rec=start(record_cmd,True)
play_start=time.time();play=subprocess.Popen(['paplay','--device='+sink,'--volume=65536',str(out/'host_440hz.wav')])
print('RECORDING_AND_PLAYING',flush=True)
try:
 finish(rec,'record')
 if play.wait(timeout=40):raise RuntimeError('host playback failed')
finally:
 if prior_mute.endswith('yes'):subprocess.check_call(['pactl','set-sink-mute',sink,'1'])
 if play.poll() is None:play.terminate();play.wait(timeout=5)
status=run(tool+' status'+flags,'status_after',True)
s=c.open_sftp()
for src,dst in [('capture_left.wav','ref_mic.wav'),('capture_right.wav','err_mic.wav')]:s.get(remote+'/'+src,str(out/dst))
s.close();c.close()
summary={'board':'192.168.1.138','remote_directory':remote,'host_sink':sink,'tone_hz':440,'tone_duration_s':30,'tone_peak_fraction':0.06,'record_requested_s':30,'record_ssh_start_unix':record_start,'playback_launch_unix':play_start,'timing_note':'Independent host/board starts; no sample-accurate synchronization.','channels':{}}
for name in ['ref_mic','err_mic']:
 with wave.open(str(out/(name+'.wav')),'rb') as w:
  assert w.getnchannels()==1 and w.getsampwidth()==3 and w.getframerate()==24000 and w.getnframes()==720000
  raw=w.readframes(w.getnframes()); rate=w.getframerate()
 vals=array('i',(int.from_bytes(raw[i:i+3],'little',signed=True) for i in range(0,len(raw),3)))
 peak=max(abs(x) for x in vals);rms=math.sqrt(sum(x*x for x in vals)/len(vals));clip=sum(x>=8388607 or x<=-8388608 for x in vals)
 seg=vals[5*rate:25*rate]; a=sum(v*math.cos(2*math.pi*440*i/rate) for i,v in enumerate(seg));b=sum(v*math.sin(2*math.pi*440*i/rate) for i,v in enumerate(seg));tone=2*math.hypot(a,b)/len(seg)
 summary['channels'][name]={'frames':len(vals),'sample_rate':rate,'bits':24,'peak_fraction':peak/8388608,'rms_fraction':rms/8388608,'peak_dbfs':20*math.log10(peak/8388608) if peak else None,'rms_dbfs':20*math.log10(rms/8388608) if rms else None,'clipped_samples':clip,'tone_440hz_amplitude_fraction_5_to_25s':tone/8388608}
 for_sec=[]
 for sec in range(2,28):
  v=vals[sec*rate:(sec+1)*rate];p=max(abs(k) for k in v);r=math.sqrt(sum(k*k for k in v)/rate)
  a=sum(k*math.cos(2*math.pi*440*i/rate) for i,k in enumerate(v));b=sum(k*math.sin(2*math.pi*440*i/rate) for i,k in enumerate(v))
  for_sec.append({'start_s':sec,'peak_fraction':p/8388608,'rms_fraction':r/8388608,'tone_amplitude_fraction':2*math.hypot(a,b)/rate/8388608})
 summary['channels'][name]['one_second_windows']=for_sec
summary['anc_enabled']=False
summary['raw_recording_note']='Raw ADC samples before digital microphone gain. Host amplitude 6%, stream unity; sink configuration saved separately.'
(out/'summary.json').write_text(json.dumps(summary,indent=2));print(json.dumps(summary,indent=2),flush=True)
assert 'wav_record_ovf=0' in status and 'live_faults=0x0' in status
print('CAPTURE_COMPLETE',out,flush=True)
