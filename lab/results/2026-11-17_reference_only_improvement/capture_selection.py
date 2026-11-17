"""Measure raw levels; choose bounded host volume and conservative digital gains."""
import os
for k in ('OPENSSL_CONF','OPENSSL_MODULES','OPENSSL_ENGINES'):os.environ.pop(k,None)
import json,re,shlex,subprocess,time,hashlib
from pathlib import Path
import numpy as np,paramiko
from scipy.io import wavfile
from scipy.signal import welch,chirp
P=Path(__file__).resolve().parent;ROOT=P.parents[2];FS=24000
assert not (P/'capture.json').exists()
pw=re.search(r'`ubuntu`/`([^`]+)`',(ROOT/'AGENTS.md').read_text())[1]
TOOL='/home/ubuntu/kr260_axil_dma/engine3_trace3_test/kr260_anc_tool'
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.2.226',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=12)
r={'captures':{},'anc_enabled':False};player=None
remote='/home/ubuntu/kr260_axil_dma/setup_'+time.strftime('%Y%m%d_%H%M%S');r['remote']=remote

def run(cmd,label,root=True):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd) if root else cmd,timeout=40)
 if root:i.write(pw+'\n');i.flush()
 out=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();i.close();o.close();e.close();(P/(label+'.txt')).write_text(out)
 assert rc==0,(label,out);return out

def local(args):return subprocess.check_output(args,text=True).strip()
def read(path):
 fs,x=wavfile.read(path);assert fs==FS
 return x.astype(float)/2**(x.dtype.itemsize*8-1)
def metrics(x):
 f,p=welch(x[FS:],FS,nperseg=FS)
 return dict(peak=float(max(abs(x))),settled_peak=float(max(abs(x[FS:]))),rms=float(np.std(x[FS:])),clipped=int((abs(x)>=.9999).sum()),tone440=float(np.sqrt(p[abs(f-440)<=5].sum())),band=float(np.sqrt(p[(f>=180)&(f<=3400)].sum())))
def collect(label,seconds=4,extra=''):
 run(TOOL+f' record -n {seconds*FS} -B 24 -o {remote}/{label}'+flags+extra,label)
 out={}
 for side in ('left','right'):
  s.get(remote+'/'+label+'_'+side,str(P/(label+'_'+side+'.wav')));out[side]=metrics(read(P/(label+'_'+side+'.wav')))
 r['captures'][label]=out
 status=run(TOOL+' status'+flags,label+'_status');assert 'live_faults=0x0' in status and 'wav_record_ovf=0' in status
 assert all(v['clipped']==0 and v['peak']<.8 for v in out.values()),out
 print(label,json.dumps(out),flush=True);return out

def stop():
 global player
 if player and player.poll() is None:player.terminate();player.wait(timeout=5)
 player=None

def host_capture(label,path,volume,seconds=4):
 global player
 player=subprocess.Popen(['paplay','--device='+sink,'--volume=65536',str(path)]);time.sleep(.5)
 subprocess.run(['pactl','set-sink-volume',sink,str(volume)+'%'],check=True);subprocess.run(['pactl','set-sink-mute',sink,'0'],check=True);time.sleep(1)
 before=local(['pactl','get-sink-volume',sink]);assert str(volume)+'%' in before
 out=collect(label,seconds)
 after=local(['pactl','get-sink-volume',sink]);assert str(volume)+'%' in after and player.poll() is None
 r[label+'_volume']=[before,after];stop();return out
try:
 assert subprocess.run(['pgrep','-x','paplay'],capture_output=True).returncode==1
 assert not run('pgrep -x kr260_anc_tool || true','idle').strip()
 names=run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done','uio');dev={v.split(maxsplit=1)[1]:'/dev/'+v.split('/')[4] for v in names.splitlines()};flags=' -r '+dev['kr260_axil_regs']+' -u '+dev['dma']+' --ref-gain 1 --err-gain 0.5'
 assert 'version=0x46584432 (ok)' in run(TOOL+' status'+flags,'status_before')
 run('mkdir -p '+remote,'mkdir',root=False);s=c.open_sftp();sink=local(['pactl','get-default-sink']);r['sink']=sink;r['volume_before']=local(['pactl','get-sink-volume',sink])
 quiet=collect('quiet',8)
 from scipy.signal import butter,sosfilt
 sos=butter(4,[100,5000],btype='bandpass',fs=FS,output='sos')
 r['probe']={'type':'band-limited Gaussian white noise','bands_hz':[[180,1000],[180,400]],'peak':0.04,'host_volume_percent':50,'seeds':[17111701,17111702],'anc':'disabled','input_gains':[1,.5]}
 for label,seed in [('selection_flat',17111701),('selection_low',17111702)]:
  sos=butter(4,[180,1000 if label=='selection_flat' else 400],btype='bandpass',fs=FS,output='sos')
  rng=np.random.default_rng(seed);x=sosfilt(sos,rng.standard_normal(45*FS));x*=.04/max(abs(x));t=np.arange(len(x))/FS;fade=np.clip(np.minimum(t/.05,(t[-1]-t)/.05),0,1);x*=fade
  wavfile.write(P/(label+'_stimulus.wav'),FS,np.rint(32767*x).astype(np.int16))
  r[label+'_stimulus_sha256']=hashlib.sha256((P/(label+'_stimulus.wav')).read_bytes()).hexdigest()
  host_capture(label,P/(label+'_stimulus.wav'),50,30)
 # Independent selection seeds only; no repeated clip crosses the data split.
 r['complete']=True
finally:
 stop()
 if 'dev' in globals():
  code='import mmap,struct;f=open('+repr(dev['kr260_axil_regs'])+',"r+b",buffering=0);m=mmap.mmap(f.fileno(),4096);struct.pack_into("<I",m,16,0);struct.pack_into("<I",m,20,1);print([struct.unpack_from("<I",m,a)[0] for a in (8,16,20)])'
  run('python3 -c '+shlex.quote(code),'mute')
 if 'flags' in globals():
  r['final_status']=run(TOOL+' status'+flags,'final_status')
 r['selected_input_gains']={'left':1,'right':0.5}
 (P/'levels.json').write_text(json.dumps(r,indent=2)+'\n')
 (P/'capture.json').write_text(json.dumps(r,indent=2)+'\n');c.close()
