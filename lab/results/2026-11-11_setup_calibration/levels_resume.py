"""Measure raw levels; choose bounded host volume and conservative digital gains."""
import os
for k in ('OPENSSL_CONF','OPENSSL_MODULES','OPENSSL_ENGINES'):os.environ.pop(k,None)
import json,re,shlex,subprocess,time,hashlib
from pathlib import Path
import numpy as np,paramiko
from scipy.io import wavfile
from scipy.signal import welch,chirp
P=Path(__file__).resolve().parent;ROOT=P.parents[2];FS=24000

pw=re.search(r'`ubuntu`/`([^`]+)`',(ROOT/'AGENTS.md').read_text())[1]
TOOL='/home/ubuntu/kr260_axil_dma/engine3_test/kr260_anc_tool'
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.2.226',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=12)
r=json.loads((P/'levels.json').read_text());player=None
remote=r['remote']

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

def host_capture(label,path,volume):
 global player
 player=subprocess.Popen(['paplay','--device='+sink,'--volume=65536',str(path)]);time.sleep(.5)
 subprocess.run(['pactl','set-sink-volume',sink,str(volume)+'%'],check=True);subprocess.run(['pactl','set-sink-mute',sink,'0'],check=True);time.sleep(1)
 before=local(['pactl','get-sink-volume',sink]);assert str(volume)+'%' in before
 out=collect(label)
 after=local(['pactl','get-sink-volume',sink]);assert str(volume)+'%' in after and player.poll() is None
 r[label+'_volume']=[before,after];stop();return out
try:
 names=run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done','resume_uio');dev={v.split(maxsplit=1)[1]:'/dev/'+v.split('/')[4] for v in names.splitlines()};flags=' -r '+dev['kr260_axil_regs']+' -u '+dev['dma']+' --ref-gain 0.5 --err-gain 0.5'
 assert not run('pgrep -x kr260_anc_tool || true','resume_idle').strip()
 run('chown ubuntu:ubuntu '+shlex.quote(remote),'upload_permissions')
 s=c.open_sftp();sink=r['sink'];chosen=50
 # Independent bounded DAC probe; WAV playback bypasses ANC gain/limiter, so amplitude is limited in the WAV itself.
 t=np.arange(6*FS)/FS;fade=np.clip(np.minimum(t/.1,(t[-1]-t)/.1),0,1)
 x=chirp(t,150,t[-1],3400,method='logarithmic')*fade/512
 wavfile.write(P/'board_probe.wav',FS,np.rint(32767*x).astype(np.int16));s.put(str(P/'board_probe.wav'),remote+'/board_probe.wav')
 run(TOOL+f' wav-loopback -i {remote}/board_probe.wav -o {remote}/board_probe -B 24 -T 300'+flags,'board_probe')
 out={}
 for side in ('left','right'):
  s.get(remote+'/board_probe_'+side,str(P/('board_probe_'+side+'.wav')));out[side]=metrics(read(P/('board_probe_'+side+'.wav')))
 r['captures']['board_probe']=out;assert all(v['clipped']==0 and v['peak']<.8 for v in out.values()),out
 print('board_probe',json.dumps(out),flush=True)
 gains={}
 for side in ('left','right'):
  peak=max(v[side]['peak'] for v in r['captures'].values())
  gains[side]=max(g for g in (.125,.25,.5,1.) if peak*g<=.25)
 r['selected_host_volume_percent']=chosen;r['selected_input_gains']=gains
 collect('final_quiet',3, ' --ref-gain '+str(gains['left'])+' --err-gain '+str(gains['right']))
 r['complete']=True
finally:
 stop()
 if 'flags' in globals():
  r['final_status']=run(TOOL+' status'+flags,'final_status')
 (P/'levels.json').write_text(json.dumps(r,indent=2)+'\n');c.close()
