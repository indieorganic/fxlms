"""ANC-off dual raw-mic capture: 5 s quiet, then two 10 s noise records."""
import os
for k in ('OPENSSL_CONF','OPENSSL_ENGINES','OPENSSL_MODULES'):os.environ.pop(k,None)
import json,re,shlex,subprocess,time,threading,hashlib,wave
from pathlib import Path
import paramiko
P=Path(__file__).resolve().parent;ROOT=P.parents[2];HOST='192.168.2.226';TOOL='/home/ubuntu/kr260_axil_dma/engine3_test/kr260_anc_tool'
assert not (P/'capture.json').exists(),'Preserve previous capture'
source=ROOT/'lab/results/2026-10-14_three_core_noise_repeat/acoustic/noise2.wav'
with wave.open(str(source),'rb') as w:
 assert w.getnchannels()==2
 width=w.getsampwidth();rate=w.getframerate();raw=w.readframes(w.getnframes())
mono=b''.join(raw[i:i+width] for i in range(0,len(raw),2*width))
with wave.open(str(P/'source.wav'),'wb') as w:
 w.setnchannels(1);w.setsampwidth(width);w.setframerate(rate);w.writeframes(mono)
pw=re.search(r'`ubuntu`/`([^`]+)`',(ROOT/'AGENTS.md').read_text())[1]
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect(HOST,username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=12)
r=dict(board=HOST,remote='/home/ubuntu/kr260_axil_dma/mic_mono_check_'+time.strftime('%Y%m%d_%H%M%S'),source_sha256=hashlib.sha256((P/'source.wav').read_bytes()).hexdigest(),parent_source_sha256=hashlib.sha256(source.read_bytes()).hexdigest(),source_channels=1,setup='user changed host speaker to mono; mono WAV uses original left samples without summing',captures=[],volume_events=[],anc=False,raw_capture=True)
player=None;watch=None;done=threading.Event()
def run(cmd,label,root=False):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd) if root else cmd,timeout=35)
 if root:i.write(pw+'\n');i.flush()
 out=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();(P/(label+'.txt')).write_text(out)
 if rc:raise RuntimeError(label+': '+out)
 return out

def monitor():
 while not done.wait(.4):
  v=subprocess.check_output(['pactl','get-sink-volume',sink],text=True)
  if '75%' not in v:r['volume_events'].append(dict(time=time.time(),volume=v))
try:
 assert not run('pgrep -x kr260_anc_tool || true','idle').strip()
 assert subprocess.run(['pgrep','-x','paplay'],capture_output=True).returncode==1
 names=run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done','uio')
 dev={v.split(maxsplit=1)[1]:'/dev/'+v.split('/')[4] for v in names.splitlines()}
 flags=' -r '+dev['kr260_axil_regs']+' -u '+dev['dma']
 assert 'version=0x46584533 (ok)' in run(TOOL+' status'+flags,'status_before',True)
 code='import mmap,struct;f=open('+repr(dev['kr260_axil_regs'])+',"rb",buffering=0);m=mmap.mmap(f.fileno(),4096,access=mmap.ACCESS_READ);print([struct.unpack_from("<I",m,a)[0] for a in (8,16,20)])'
 assert json.loads(run('python3 -c '+shlex.quote(code),'controls_before',True))==[0,0,1]
 run('mkdir -p '+r['remote'],'mkdir');s=c.open_sftp()
 sink=subprocess.check_output(['pactl','get-default-sink'],text=True).strip();r['sink']=sink
 assert sink=='alsa_output.pci-0000_00_1f.3.analog-stereo'
 assert subprocess.check_output(['pactl','get-sink-mute',sink],text=True).strip().endswith('no')
 r['volume_before']=subprocess.check_output(['pactl','get-sink-volume',sink],text=True)
 for label,seconds in [('quiet',5),('noise1',10),('noise2',10)]:
  if label=='noise1':
   player=subprocess.Popen(['paplay','--device='+sink,'--volume=65536',str(P/'source.wav')]);time.sleep(.5)
   subprocess.run(['pactl','set-sink-volume',sink,'75%'],check=True);time.sleep(1.5)
   r['playback_volume']=subprocess.check_output(['pactl','get-sink-volume',sink],text=True)
   watch=threading.Thread(target=monitor);watch.start()
  print('RECORD',label,seconds,flush=True)
  remote=r['remote']+'/'+label
  run(TOOL+f' record -n {seconds*24000} -B 24 -o '+remote+flags+' --ref-gain 0.5 --err-gain 0.5',label,True)
  for side in ('left','right'):s.get(remote+'_'+side,str(P/(label+'_'+side+'.wav')))
  r['captures'].append(dict(label=label,seconds=seconds))
  if player:assert player.poll() is None
 r['complete']=True
finally:
 done.set()
 if watch:watch.join(timeout=2)
 if player and player.poll() is None:player.terminate();player.wait(timeout=5)
 if 'flags' in globals():
  r['status_final']=run(TOOL+' status'+flags,'status_final',True)
  r['controls_final']=json.loads(run('python3 -c '+shlex.quote(code),'controls_final',True))
 (P/'capture.json').write_text(json.dumps(r,indent=2)+'\n');c.close()
