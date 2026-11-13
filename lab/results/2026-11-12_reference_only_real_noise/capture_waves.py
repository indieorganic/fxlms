"""Matched fixed-level baseline/on captures for four real-noise source WAVs."""
import os
for k in ('OPENSSL_CONF','OPENSSL_MODULES','OPENSSL_ENGINES'):os.environ.pop(k,None)
import json,re,shlex,time,subprocess,threading,hashlib,math,sys
from pathlib import Path
import paramiko,numpy as np
from scipy.io import wavfile
from scipy.signal import resample_poly
P=Path(__file__).resolve().parent;ROOT=P.parents[2]
pw=re.search(r'`ubuntu`/`([^`]+)`',(ROOT/'AGENTS.md').read_text())[1]
D=json.loads((P/'deployment.json').read_text());TOOL=D['tool'];BASE=TOOL.rsplit('/',1)[0]+'/real_noise_test'
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.2.226',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)
flags=' -r '+D['register_uio']+' -u '+D['dma_uio']+' --ref-gain 1 --err-gain 0.5';sink='alsa_output.pci-0000_00_1f.3.analog-stereo';player=None;results={};stop=threading.Event()
def run(cmd,label,check=True):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd),timeout=65);i.write(pw+'\n');i.flush();out=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();(P/(label+'.log')).write_text(out)
 if check:assert rc==0,(label,out[-1500:])
 return rc,out
try:
 assert subprocess.run(['pgrep','-x','paplay'],capture_output=True).returncode==1
 run('mkdir -p '+BASE+'; chown ubuntu:ubuntu '+BASE,'mkdir')
 s=c.open_sftp();s.put(str(P/'guard_capture.py'),BASE+'/guard_capture.py');
 for f in ('full.hex','quarter.hex','full_off.manifest','full_on.manifest','quarter_off.manifest','quarter_on.manifest'):s.put(str(P/f),BASE+'/'+f)
 sources=[ROOT/'wave'/n for n in ('airplaneinterior.wav','citynoise.wav','citypark.wav','factoryfan.wav')]
 manifest=[]
 for source in sources:
  fs,a=wavfile.read(source);typ=a.dtype;x=a.astype(float)/(2**(np.iinfo(typ).bits-1) if np.issubdtype(typ,np.integer) else 1)
  if x.ndim==2:x=x.mean(axis=1)
  x-=x.mean();g=math.gcd(fs,48000);x=resample_poly(x,48000//g,fs//g);scale=.02/max(abs(x));x*=scale
  x=np.tile(x,math.ceil(40*48000/len(x)))[:40*48000];x[:4800]*=np.linspace(0,1,4800)
  dest=P/(source.stem+'_stimulus.wav');wavfile.write(dest,48000,(x*32767).round().astype(np.int16))
  manifest.append({'name':source.stem,'source':str(source.relative_to(ROOT)),'source_sha256':hashlib.sha256(source.read_bytes()).hexdigest(),'source_rate':fs,'source_seconds':len(a)/fs,'mono_peak_scale':scale,'host_peak_fs':.02,'stimulus_sha256':hashlib.sha256(dest.read_bytes()).hexdigest()})
 (P/'stimuli.json').write_text(json.dumps(manifest,indent=2)+'\n')
 preflight=len(sys.argv)>1 and sys.argv[1]=='preflight'
 schedule=[(manifest[0],0,'quarter'),(manifest[0],0,'full')] if preflight else [(manifest[(j+rep)%4],rep+1,'full') for rep in range(3) for j in range(4)]
 for item,rep,coef in schedule:
  name=('preflight_'+coef) if preflight else item['name']+'_r'+str(rep);results[name]={}
  states=[('off',0),('on',8388607)]
  if rep%2==0 and not preflight:states.reverse()
  for state,gain in states:
   label=name+'_'+state;wave=P/(item['name']+'_stimulus.wav');samples=[];stop.clear()
   player=subprocess.Popen(['paplay','--device='+sink,'--volume=65536',str(wave)]);time.sleep(.5);subprocess.run(['pactl','set-sink-volume',sink,'50%'],check=True);time.sleep(.5)
   def monitor():
    while not stop.is_set():
     samples.append(subprocess.check_output(['pactl','get-sink-volume',sink],text=True));stop.wait(.5)
   mon=threading.Thread(target=monitor);mon.start();print('CAPTURE',label,flush=True)
   cmd=TOOL+' reference-record --coef-manifest '+BASE+'/'+coef+'_'+state+'.manifest -s '+BASE+'/'+coef+'.hex -t 24 -g '+str(gain)+' -l 65536 --trace-three -o '+BASE+'/'+label+flags
   rc,out=run('python3 '+BASE+'/guard_capture.py --uio '+D['register_uio']+' --report '+BASE+'/'+label+'_guard.json --dac-limit 58982 -- '+cmd,label,False)
   stop.set();mon.join();player.terminate();player.wait();player=None
   for suffix in ('left.wav','right.wav','dac.wav','trace.bin','markers.txt','markers.bin','guard.json'):s.get(BASE+'/'+label+'_'+suffix,str(P/(label+'_'+suffix)))
   m=dict(l.split('=',1) for l in (P/(label+'_markers.txt')).read_text().splitlines());guard=json.loads((P/(label+'_guard.json')).read_text());peaks={}
   for side in ('left','right','dac'):
    _,y=wavfile.read(P/(label+'_'+side+'.wav'));peaks[side]=float(max(abs(y.astype(float)/2**31)))
   valid=rc==0 and m['capture_valid']=='1' and m['transport_valid']=='1' and m['live_faults']=='0' and not guard['tripped'] and all('50%' in v for v in samples) and max(peaks.values())<.8
   results[name][state]={'valid':valid,'exit_code':rc,'gain_q23':gain,'volume_checks':len(samples),'volume_stable':all('50%' in v for v in samples),'peaks':peaks,'guard':guard,'markers':m}
   (P/('preflight_captures.json' if len(sys.argv)>1 else 'captures.json')).write_text(json.dumps(results,indent=2)+'\n');print(label,'VALID' if valid else 'INVALID',json.dumps(peaks),flush=True)
   assert valid,'Failed capture preserved; stop before continuing with uncertain setup'
   if state=='off':assert peaks['dac']==0
  if preflight:
   from scipy.signal import butter,sosfiltfilt
   sos=butter(4,[180,1000],btype='bandpass',fs=24000,output='sos')
   levels=[]
   for state in ('off','on'):
    _,a=wavfile.read(P/(name+'_'+state+'_right.wav'));a=a.astype(float)/2**31;levels.append(float(np.std(sosfiltfilt(sos,a)[5*24000:26*24000])))
   reduction=20*np.log10(levels[0]/levels[1]);results[name]['preflight_band_db']=float(reduction)
   assert reduction>-3,'Preflight error grew over 3dB; stop and inspect'
  (P/(name+'.ready')).write_text('off/on capture complete\n')
finally:
 stop.set()
 if player is not None:player.terminate();player.wait()
 code='import mmap,struct;f=open('+repr(D['register_uio'])+',"r+b",buffering=0);m=mmap.mmap(f.fileno(),4096);struct.pack_into("<I",m,16,0);struct.pack_into("<I",m,20,1)'
 run('python3 -c '+shlex.quote(code),'capture_mute');(P/('preflight_captures.json' if len(sys.argv)>1 else 'captures.json')).write_text(json.dumps(results,indent=2)+'\n');c.close()
