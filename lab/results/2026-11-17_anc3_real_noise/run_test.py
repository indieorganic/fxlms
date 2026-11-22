"""Matched real-noise trials on ANC3, with bounded output and preserved failures."""
import os
for k in ('OPENSSL_CONF','OPENSSL_MODULES','OPENSSL_ENGINES'):os.environ.pop(k,None)
import json,re,shlex,time,subprocess,threading,hashlib,math
from pathlib import Path
import paramiko,numpy as np
from scipy.io import wavfile
from scipy.signal import resample_poly,butter,sosfiltfilt
P=Path(__file__).resolve().parent;R=P.parents[2];OLD=R/'lab/results/2026-11-12_reference_only_real_noise'
assert not (P/'results.json').exists(),'Do not overwrite results'
D=json.loads((P/'deployment.json').read_text());TOOL=D['tool'];BASE='/home/ubuntu/kr260_anc3/real_noise_20261117'
pw=re.search(r'`ubuntu`/`([^`]+)`',(R/'AGENTS.md').read_text())[1]
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect(D['board'],username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)
flags=' -r '+D['register_uio']+' -u '+D['dma_uio']+' --ref-gain 1 --err-gain 0.5'
player=None;stop=threading.Event();mon=None;results={'complete':False,'runs':{},'disabled':{},'calibration':{},'settings':{'host_volume_percent':50,'host_pcm_peak':.02,'ref_gain':1,'err_gain':.5,'fxlms_gain_q23':-131072,'engine_gain_q23':131072,'reference_enable_q23':8388607,'limiter_q23':65536,'guard_q23':58982}}
def save():(P/'results.json').write_text(json.dumps(results,indent=2)+'\n')
def run(cmd,label,check=True):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd),timeout=65);i.write(pw+'\n');i.flush();out=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();(P/(label+'.log')).write_text(out)
 if check:assert rc==0,(label,rc,out[-1800:])
 return rc,out

def endplay():
 global player,mon
 stop.set()
 if mon:mon.join(timeout=3);mon=None
 if player and player.poll() is None:player.terminate();player.wait(timeout=5)
 player=None

def capture(label,cmd):
 rc,out=run('python3 '+BASE+'/guard_capture.py --uio '+D['register_uio']+' --report '+BASE+'/'+label+'_guard.json --dac-limit 58982 -- '+cmd+' -o '+BASE+'/'+label+flags,label,False)
 files={}
 for suffix in ('left.wav','right.wav','markers.txt','markers.bin','guard.json'):
  try:s.get(BASE+'/'+label+'_'+suffix,str(P/(label+'_'+suffix)))
  except FileNotFoundError:pass
 m=dict(l.split('=',1) for l in (P/(label+'_markers.txt')).read_text().splitlines()) if (P/(label+'_markers.txt')).exists() else {}
 g=json.loads((P/(label+'_guard.json')).read_text());peaks={}
 for side in ('left','right'):
  f=P/(label+'_'+side+'.wav')
  if f.exists():
   fs,x=wavfile.read(f);assert fs==24000;peaks[side]=float(np.max(abs(x.astype(float)/2**31)))
 valid=rc==0 and all(m.get(k)=='1' for k in ('capture_valid','transport_valid','markers_valid')) and m.get('live_faults')=='0' and not g['tripped'] and len(peaks)==2 and max(peaks.values())<.8
 return {'valid':valid,'exit_code':rc,'markers':m,'guard':g,'raw_peaks':peaks}
try:
 assert subprocess.run(['pgrep','-x','paplay'],capture_output=True).returncode==1
 assert 'version=0x414e4333 (ok)' in run(TOOL+' status'+flags,'initial_status')[1]
 assert not run('pgrep -x kr260_anc_tool || true','idle')[1].strip()
 run('mkdir -p '+BASE+'; chown ubuntu:ubuntu '+BASE,'mkdir');s=c.open_sftp()
 for f in ('full.hex','full_on.manifest'):s.put(str(OLD/f),BASE+'/'+f)
 s.put(str(P/'guard_capture.py'),BASE+'/guard_capture.py')
 for label in ('identify_a','identify_b'):
  print('CALIBRATION',label,flush=True)
  r=capture(label,TOOL+' identify-record -t 20 -g 131072 -l 65536')
  # Identification deliberately uses its own marker contract.
  r['valid']=r['exit_code']==0 and r['markers'].get('capture_valid')=='1' and r['markers'].get('transport_valid')=='1' and not r['guard']['tripped'] and max(r['raw_peaks'].values())<.8
  results['calibration'][label]=r;save();assert r['valid'],r
  s.get(BASE+'/'+label+'_shat.hex',str(P/(label+'_shat.hex')))
 assert any(int(w,16) for w in (P/'identify_b_shat.hex').read_text().split())
 sink=subprocess.check_output(['pactl','get-default-sink'],text=True).strip();results['sink']=sink
 sources=('airplaneinterior','citynoise','citypark','factoryfan');stimuli=[]
 for name in sources:
  source=R/'wave'/(name+'.wav');fs,a=wavfile.read(source);x=a.astype(float)/(2**(np.iinfo(a.dtype).bits-1) if np.issubdtype(a.dtype,np.integer) else 1)
  if x.ndim==2:x=x.mean(axis=1)
  x-=x.mean();d=math.gcd(fs,48000);x=resample_poly(x,48000//d,fs//d);scale=.02/max(abs(x));x*=scale
  x=np.tile(x,math.ceil(40*48000/len(x)))[:40*48000];x[:4800]*=np.linspace(0,1,4800)
  dest=P/(name+'_stimulus.wav');wavfile.write(dest,48000,np.rint(x*32767).astype(np.int16))
  stimuli.append({'name':name,'source_sha256':hashlib.sha256(source.read_bytes()).hexdigest(),'source_seconds':len(a)/fs,'scale':scale,'stimulus_sha256':hashlib.sha256(dest.read_bytes()).hexdigest()})
 (P/'stimuli.json').write_text(json.dumps(stimuli,indent=2)+'\n')
 for rep in range(2):
  for j in range(4):
   name=sources[(j+rep)%4];cores=['reference','fxlms','engine'];rotation=(j+rep)%3;cores=cores[rotation:]+cores[:rotation]
   for core in ['off']+cores:
    if core in results['disabled']:continue
    label=name+'_r'+str(rep+1)+'_'+core
    cmd=TOOL+' '+('reference-record --coef-manifest '+BASE+'/full_on.manifest -s '+BASE+'/full.hex -g 8388607' if core=='reference' else ('engine-record' if core=='engine' else 'live-record')+' -s '+BASE+'/identify_b_shat.hex -g '+str(131072 if core=='engine' else -131072 if core=='fxlms' else 0)+' --engine-id-gain 0.015625 --engine-id-err-gain 0.5')+' -t 24 -l 65536'
    checks=[];stop.clear();player=subprocess.Popen(['paplay','--device='+sink,'--volume=65536',str(P/(name+'_stimulus.wav'))]);time.sleep(.5);subprocess.run(['pactl','set-sink-volume',sink,'50%'],check=True);subprocess.run(['pactl','set-sink-mute',sink,'0'],check=True);time.sleep(.5)
    def monitor():
     while not stop.is_set():checks.append(subprocess.check_output(['pactl','get-sink-volume',sink],text=True));stop.wait(.5)
    mon=threading.Thread(target=monitor);mon.start();print('CAPTURE',label,flush=True)
    try:r=capture(label,cmd);r['playback_alive_at_completion']=player.poll() is None
    finally:endplay()
    r['volume_checks']=checks;r['volume_stable']=bool(checks) and all('50%' in q for q in checks);r['valid'] &= r['volume_stable'] and r['playback_alive_at_completion'];results['runs'][label]=r;save()
    print(label,'VALID' if r['valid'] else 'INVALID',r['raw_peaks'],flush=True)
    if not r['valid']:
     assert core!='off','Baseline failure stops experiment'
     results['disabled'][core]='Failed guarded capture '+label;save();continue
    if core!='off':
     def level(tag):
      fs,a=wavfile.read(P/(tag+'_right.wav'));return float(np.std(sosfiltfilt(butter(4,[180,1000],btype='bandpass',fs=fs,output='sos'),a.astype(float)/2**31)[5*fs:26*fs]))
     reduction=20*np.log10(level(name+'_r'+str(rep+1)+'_off')/level(label));r['preliminary_band_reduction_db']=float(reduction);save();print('PRELIMINARY_DB',label,reduction,flush=True)
     if reduction < -3:results['disabled'][core]='Error band grew >3 dB in '+label;save()
 results['complete']=True
finally:
 endplay()
 code='import mmap,struct;f=open('+repr(D['register_uio'])+',"r+b",buffering=0);m=mmap.mmap(f.fileno(),4096);struct.pack_into("<I",m,16,0);struct.pack_into("<I",m,20,1);print({str(a):struct.unpack_from("<I",m,a)[0] for a in (8,16,20,152,156)})'
 run('python3 -c '+shlex.quote(code),'final_mute');save();c.close()
