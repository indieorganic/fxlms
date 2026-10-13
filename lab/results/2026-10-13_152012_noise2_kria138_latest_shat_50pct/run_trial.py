import sys,paramiko,re,shlex,time,subprocess,wave,math,struct,json,hashlib
from pathlib import Path
from array import array
repo=Path('/data/github/fxlms'); stamp=time.strftime('%Y-%m-%d_%H%M%S')
out=Path(sys.argv[1]).resolve(); assert (out/'host_noise2.wav').exists()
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
   (out/'failure.json').write_text(json.dumps({'board':'192.168.1.138','failed_stage':label,'return_code':rc,'stimulus':'300/440/600 Hz tones plus 180–1000 Hz Gaussian noise','host_peak_fraction':.06,'ref_gain':.5,'err_gain':.5,'output_gain_q23':-4194304,'valid_anc_measurement':False},indent=2))
  raise RuntimeError(label+' failed '+str(rc))
 return text
def run(cmd,label,root=False):return finish(start(cmd,root),label)
assert run('hostname','hostname').strip()=='kria'
run('if pgrep -x kr260_anc_tool; then exit 1; fi','idle')
assert 'd8a4d7ed9f76cecffa1e1303a97af0e1acda950513ea54d779d5a1d175f2ca03' in run('sha256sum /lib/firmware/xilinx/kr260_axil_dma_drain/kr260_axil_dma_top.bit.bin','firmware_hash')
apps=run('xmutil listapps','apps',True)
assert any(l.split()[0]=='kr260_axil_dma_drain' and l.split()[-1].rstrip(',')=='0' for l in apps.splitlines() if l.split())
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
tool=base+'/drain_test/kr260_anc_tool';flags=' -r '+reg+' -u '+dma
status=run(tool+' status'+flags,'status_before',True)
assert 'record_caps=0x52454332' in status
assert 'audio_clk_locked=1' in status and 'version=0x46584c31 (ok)' in status
assert 'SELFTEST_PASS' in run(tool+' selftest'+flags,'selftest',True)
# Use the newly recorded, clipping-checked identification from this speaker.
prepared=Path(sys.argv[2]).resolve()
shat=prepared/'id_1_shat.hex'
assert shat.exists()
# Require a complete, unclipped error capture from identification.
with wave.open(str(prepared/'id_1_right.wav'),'rb') as w:
 assert w.getnframes()==624000 and w.getsampwidth()==3
 raw=w.readframes(w.getnframes())
raw_values=[int.from_bytes(raw[i:i+3],'little',signed=True) for i in range(0,len(raw),3)]
assert not any(v in (-8388608,8388607) for v in raw_values), 'Identification error ADC clipped'
s=c.open_sftp();s.put(str(shat),remote+'/shat.hex');(out/'shat.hex').write_text(shat.read_text())
(out/'identification_source.txt').write_text(str(prepared)+'\n')
print('PREPARED_IDENTIFICATION_LOADED',flush=True)
gain=-4194304
settings=' -g '+str(gain)+' --ref-gain 0.5 --err-gain 0.5'
mute=subprocess.check_output(['pactl','get-sink-mute',sink],text=True).strip()
subprocess.run(['pactl','set-sink-mute',sink,'0'],check=True)
play=subprocess.Popen(['paplay','--device='+sink,'--volume=65536',str(out/'host_noise2.wav')])
try:
 time.sleep(.5)
 run(tool+' record -n 72000 -B 24 -o '+remote+'/preflight'+flags,'preflight',True)
 for side in ('left','right'):
  target=out/('preflight_'+side+'.wav');s.get(remote+'/preflight_'+side,str(target))
  with wave.open(str(target),'rb') as w:raw=w.readframes(w.getnframes())
  values=[int.from_bytes(raw[i:i+3],'little',signed=True) for i in range(0,len(raw),3)]
  assert not any(v in (-8388608,8388607) for v in values), 'Host-tone preflight ADC clipped: '+side
  segment=values[24000:48000]
  mean=sum(segment)/len(segment)
  ac_rms=math.sqrt(sum((v-mean)**2 for v in segment)/len(segment))/8388608
  print('PREFLIGHT_AC_RMS',side,ac_rms,flush=True)
  assert ac_rms>0.0003, 'No useful microphone signal: '+side
 print('ANC_TRIAL_RUNNING' ,flush=True)
 run(tool+' live-record -t 24 -s '+remote+'/shat.hex -o '+remote+'/anc'+settings+flags,'live-record',True)
 assert play.wait(timeout=40)==0
finally:
 if play.poll() is None:play.terminate();play.wait(timeout=5)
 subprocess.run(['pactl','set-sink-mute',sink,'1' if mute.endswith('yes') else '0'],check=True)
subprocess.run(['pactl','set-sink-mute',sink,'1' if mute.endswith('yes') else '0'],check=True)
status=run(tool+' status'+flags,'status_after',True)
for src,dst in [('anc_left.wav','ref_mic.wav'),('anc_right.wav','err_mic.wav'),('anc_markers.txt','markers.txt')]:s.get(remote+'/'+src,str(out/dst))
s.close();c.close()
meta=dict(line.split('=',1) for line in (out/'markers.txt').read_text().splitlines())
meta={k:int(v) for k,v in meta.items()}
assert meta['sample_rate']==24000 and meta['frames']==720000
assert 0<meta['anc_first_frame']<meta['anc_last_frame']<meta['frames']
summary={'board':'192.168.1.138','remote_directory':remote,'output_gain_q23':gain,'identification_gain_q23':4194304,'ref_gain':.5,'err_gain':.5,'markers':meta,'stimulus':'host_noise2.wav','identification_source':str(prepared),'channels':{}}
for name in ('ref_mic','err_mic'):
 with wave.open(str(out/(name+'.wav')),'rb') as w:
  assert w.getsampwidth()==3 and w.getnchannels()==1 and w.getframerate()==24000 and w.getnframes()==720000
  raw=w.readframes(w.getnframes())
 vals=array('i',(int.from_bytes(raw[i:i+3],'little',signed=True) for i in range(0,len(raw),3)))
 summary['channels'][name]={'peak_fraction':max(abs(v) for v in vals)/8388608,'clipped_samples':sum(v>=8388607 or v<=-8388608 for v in vals)}
summary['valid_transport']='wav_record_ovf=0' in status and 'live_faults=0x0' in status
summary['unclipped']=all(v['clipped_samples']==0 for v in summary['channels'].values())
(out/'capture.json').write_text(json.dumps(summary,indent=2)+'\n');print(json.dumps(summary,indent=2),flush=True)
assert summary['valid_transport']
print('TRIAL_COMPLETE',out,flush=True)
