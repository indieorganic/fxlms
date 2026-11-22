"""Bounded level calibration on the ANC3 image (adapted from 2026-11-17); no adaptive ANC."""
import os
for k in ('OPENSSL_CONF','OPENSSL_MODULES','OPENSSL_ENGINES'):os.environ.pop(k,None)
import json,re,shlex,subprocess,time,threading
from pathlib import Path
import numpy as np,paramiko
from scipy.io import wavfile
from scipy.signal import butter,sosfilt,welch
P=Path(__file__).resolve().parent;ROOT=P.parents[2];FS=24000
assert not (P/'results.json').exists(),'Preserve previous measurements'
pw=re.search(r'`ubuntu`/`([^`]+)`',(ROOT/'AGENTS.md').read_text())[1]
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.2.226',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)
tool='/home/ubuntu/kr260_anc3/test/kr260_anc_tool';remote='/home/ubuntu/kr260_anc3/setup_20261121'
r={'captures':{},'adaptive_anc_enabled':False,'complete':False};player=None;stop=threading.Event();mon=None

def run(cmd,label,root=True):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd) if root else cmd,timeout=60)
 if root:i.write(pw+'\n');i.flush()
 out=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();(P/(label+'.log')).write_text(out);assert rc==0,(label,out[-1500:]);return out

def local(args):return subprocess.check_output(args,text=True).strip()
def metrics(x):
 f,psd=welch(x,FS,nperseg=min(FS,len(x)));df=f[1]-f[0]
 return {'peak_fs':float(np.max(abs(x))),'dc_fs':float(np.mean(x)),'ac_rms_fs':float(np.std(x)),'clipped_samples':int(np.count_nonzero(abs(x)>=.9999)),'tone440_rms_fs':float(np.sqrt(np.sum(psd[abs(f-440)<=5])*df)),'band180_1000_rms_fs':float(np.sqrt(np.sum(psd[(f>=180)&(f<=1000)])*df))}
def fetch(label,ident=False):
 out={}
 for side in ('left','right'):
  suffix=side+'.wav' if ident else side
  s.get(remote+'/'+label+'_'+suffix,str(P/(label+'_'+side+'.wav')))
  fs,x=wavfile.read(P/(label+'_'+side+'.wav'));assert fs==FS;x=x.astype(float)/2147483648
  out[side]=metrics(x);out[side]['settled']=metrics(x[4*FS:10*FS] if ident else x[FS:])
  if ident:out[side]['before']=metrics(x[FS:2*FS])
 r['captures'][label]=out
 status=run(tool+' status'+flags,label+'_status');assert 'live_faults=0x0' in status and 'wav_record_ovf=0' in status
 print(label,json.dumps(out),flush=True)
 assert all(m['clipped_samples']==0 and m['peak_fs']<.8 for m in out.values()),'Raw microphone level too high; diagnostic retained'
 return out

def record(label):
 run(tool+' record -n 144000 -B 24 -o '+remote+'/'+label+flags,label);return fetch(label)
def endplay():
 global player,mon
 stop.set()
 if mon:mon.join(timeout=3);mon=None
 if player and player.poll() is None:player.terminate();player.wait(timeout=5)
 player=None

def host(label,wav,volume):
 global player,mon
 samples=[];stop.clear();player=subprocess.Popen(['paplay','--device='+sink,'--volume=65536',str(wav)]);time.sleep(.5)
 subprocess.run(['pactl','set-sink-volume',sink,str(volume)+'%'],check=True);subprocess.run(['pactl','set-sink-mute',sink,'0'],check=True);time.sleep(.5)
 def monitor():
  while not stop.is_set():samples.append(local(['pactl','get-sink-volume',sink]));stop.wait(.5)
 mon=threading.Thread(target=monitor);mon.start()
 try:
  data=record(label);assert player.poll() is None
 finally:endplay()
 assert samples and all(str(volume)+'%' in v for v in samples)
 r[label+'_volume_checks']=samples;return data
try:
 assert subprocess.run(['pgrep','-x','paplay'],capture_output=True).returncode==1
 assert not run('pgrep -x kr260_anc_tool || true','idle').strip()
 r['apps']=run('xmutil listapps','apps')
 names=run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done','uio');dev={v.split(maxsplit=1)[1]:'/dev/'+v.split('/')[4] for v in names.splitlines()}
 flags=' -r '+dev['kr260_axil_regs']+' -u '+dev['dma']+' --ref-gain 1 --err-gain 0.5'
 status=run(tool+' status'+flags,'status_before');assert 'version=0x414e4333 (ok)' in status and 'audio_clk_locked=1' in status
 run('mkdir -p '+remote+'; chown ubuntu:ubuntu '+remote,'mkdir');s=c.open_sftp()
 run('if [ ! -e /dev/udmabuf0 ]; then insmod /home/ubuntu/udmabuf/u-dma-buf.ko udmabuf0=4194304; fi','dma_buffer')
 sink=local(['pactl','get-default-sink']);assert sink=='alsa_output.pci-0000_00_1f.3.analog-stereo';r['sink']=sink;r['host_volume_before']=local(['pactl','get-sink-volume',sink])
 quiet=record('quiet_before')
 t=np.arange(20*FS)/FS;fade=np.clip(np.minimum(t/.05,(t[-1]-t)/.05),0,1)
 wavfile.write(P/'tone440.wav',FS,np.rint(.02*fade*np.sin(2*np.pi*440*t)*32767).astype(np.int16))
 rng=np.random.default_rng(1117);x=sosfilt(butter(4,[180,1000],btype='bandpass',fs=FS,output='sos'),rng.standard_normal(len(t)));x*=.04/max(abs(x));wavfile.write(P/'noise.wav',FS,np.rint(x*fade*32767).astype(np.int16))
 chosen=30
 for volume in (30,40,50):
  data=host('host_tone_'+str(volume),P/'tone440.wav',volume)
  if max(v['settled']['peak_fs'] for v in data.values())>.5:break  # settled window excludes known startup transient
  chosen=volume
 r['selected_host_volume_percent']=chosen
 host('host_noise',P/'noise.wav',chosen)
 s.put(str(P/'guard_capture.py'),remote+'/guard_capture.py')
 for gain in (32768,65536,131072):
  label='anc_speaker_'+str(gain)
  cmd=tool+' identify-record -t 8 -g '+str(gain)+' -l 65536 -o '+remote+'/'+label+flags
  run('python3 '+remote+'/guard_capture.py --uio '+dev['kr260_axil_regs']+' --report '+remote+'/'+label+'_guard.json --dac-limit 58982 -- '+cmd,label)
  for suffix in ('markers.txt','markers.bin','shat.hex','guard.json'):s.get(remote+'/'+label+'_'+suffix,str(P/(label+'_'+suffix)))
  m=dict(l.split('=',1) for l in (P/(label+'_markers.txt')).read_text().splitlines());g=json.loads((P/(label+'_guard.json')).read_text());assert m['capture_valid']=='1' and m['transport_valid']=='1' and m['live_faults']=='0' and not g['tripped']
  data=fetch(label,True)
  if max(v['settled']['peak_fs'] for v in data.values())>.5:break  # settled window excludes known startup transient
 record('quiet_after');r['complete']=True
finally:
 endplay()
 if 'dev' in globals():
  code='import mmap,struct,json;f=open('+repr(dev['kr260_axil_regs'])+',"r+b",buffering=0);m=mmap.mmap(f.fileno(),4096);struct.pack_into("<I",m,16,0);struct.pack_into("<I",m,20,1);print({str(a):struct.unpack_from("<I",m,a)[0] for a in (8,16,20,152,156)})'
  r['final_controls']=run('python3 -c '+shlex.quote(code),'final_mute')
 r['configured_digital_gains']={'reference':1,'error':.5}
 (P/'results.json').write_text(json.dumps(r,indent=2)+'\n');c.close()
