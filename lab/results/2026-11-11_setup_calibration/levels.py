"""Measure raw levels; choose bounded host volume and conservative digital gains."""
import os
for k in ('OPENSSL_CONF','OPENSSL_MODULES','OPENSSL_ENGINES'):os.environ.pop(k,None)
import json,re,shlex,subprocess,time,hashlib
from pathlib import Path
import numpy as np,paramiko
from scipy.io import wavfile
from scipy.signal import welch,chirp
P=Path(__file__).resolve().parent;ROOT=P.parents[2];FS=24000
assert not (P/'levels.json').exists()
pw=re.search(r'`ubuntu`/`([^`]+)`',(ROOT/'AGENTS.md').read_text())[1]
TOOL='/home/ubuntu/kr260_axil_dma/engine3_test/kr260_anc_tool'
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

def host_capture(label,path,volume):
 global player
 player=subprocess.Popen(['paplay','--device='+sink,'--volume=65536',str(path)]);time.sleep(.5)
 subprocess.run(['pactl','set-sink-volume',sink,str(volume)+'%'],check=True);subprocess.run(['pactl','set-sink-mute',sink,'0'],check=True);time.sleep(1)
 before=local(['pactl','get-sink-volume',sink]);assert str(volume)+'%' in before
 out=collect(label)
 after=local(['pactl','get-sink-volume',sink]);assert str(volume)+'%' in after and player.poll() is None
 r[label+'_volume']=[before,after];stop();return out
try:
 assert subprocess.run(['pgrep','-x','paplay'],capture_output=True).returncode==1
 assert not run('pgrep -x kr260_anc_tool || true','idle').strip()
 names=run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done','uio');dev={v.split(maxsplit=1)[1]:'/dev/'+v.split('/')[4] for v in names.splitlines()};flags=' -r '+dev['kr260_axil_regs']+' -u '+dev['dma']+' --ref-gain 0.5 --err-gain 0.5'
 assert 'version=0x46584533 (ok)' in run(TOOL+' status'+flags,'status_before')
 run('mkdir -p '+remote,'mkdir',root=False);s=c.open_sftp();sink=local(['pactl','get-default-sink']);r['sink']=sink;r['volume_before']=local(['pactl','get-sink-volume',sink])
 quiet=collect('quiet',3)
 t=np.arange(20*FS)/FS;fade=np.clip(np.minimum(t/.05,(t[-1]-t)/.05),0,1);wavfile.write(P/'host440.wav',FS,np.rint(32767*.06*fade*np.sin(2*np.pi*440*t)).astype(np.int16))
 chosen=None
 for vol in (50,62,75):
  m=host_capture('host440_'+str(vol),P/'host440.wav',vol)
  snr={side:float(20*np.log10(max(m[side]['tone440'],1e-15)/max(quiet[side]['tone440'],1e-15))) for side in m}
  r['snr_'+str(vol)]=snr
  if min(snr.values())>=20 and min(v['tone440'] for v in m.values())>=.002:
   chosen=vol;break
  if max(v['peak'] for v in m.values())>.5:break
 assert chosen is not None,'Insufficient clean excitation at tested levels; inspect setup'
 noise=ROOT/'lab/results/2026-10-23_two_core_multitone_9to12/acoustic/mix12.wav';r['validation_stimulus_sha256']=hashlib.sha256(noise.read_bytes()).hexdigest()
 host_capture('host_mix12',noise,chosen)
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
