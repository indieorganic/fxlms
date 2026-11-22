"""Random-noise three-core ANC3 trials with interleaved ANC-off baselines.

Adapted from ../2026-11-17_anc3_real_noise/run_test.py. Changes: a fresh seeded
non-repeating 180-1000 Hz noise stimulus (0.04 FS peak, the 2026-11-21 calibration
noise level), error gain 0.75, and ANC-off baselines before and after every core.
Guards, limiter, output gains, failure handling and cleanup are unchanged.
"""
import os
for k in ('OPENSSL_CONF','OPENSSL_MODULES','OPENSSL_ENGINES'):os.environ.pop(k,None)
import json,re,shlex,time,subprocess,threading,hashlib
from pathlib import Path
import paramiko,numpy as np
from scipy.io import wavfile
from scipy.signal import butter,sosfilt,sosfiltfilt
P=Path(__file__).resolve().parent;R=P.parents[2];OLD=R/'lab/results/2026-11-12_reference_only_real_noise'
assert not (P/'results.json').exists(),'Do not overwrite results'
D={'board':'192.168.2.226','app':'kr260_anc3','tool':'/home/ubuntu/kr260_anc3/test/kr260_anc_tool','register_uio':'/dev/uio5','dma_uio':'/dev/uio4'}
TOOL=D['tool'];BASE='/home/ubuntu/kr260_anc3/random_noise_20261121';ERR_GAIN=0.75;SEED=20261121
pw=re.search(r'`ubuntu`/`([^`]+)`',(R/'AGENTS.md').read_text())[1]
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect(D['board'],username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)
flags=' -r '+D['register_uio']+' -u '+D['dma_uio']+' --ref-gain 1 --err-gain '+str(ERR_GAIN)
player=None;stop=threading.Event();mon=None
results={'complete':False,'runs':{},'disabled':{},'calibration':{},'deployment':D,'settings':{'host_volume_percent':50,'host_pcm_peak':.04,'ref_gain':1,'err_gain':ERR_GAIN,'fxlms_gain_q23':-131072,'engine_gain_q23':131072,'engine_id_gain':0.015625,'engine_id_err_gain':ERR_GAIN,'reference_enable_q23':8388607,'limiter_q23':65536,'guard_q23':58982,'seed':SEED}}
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
def band_level(tag):
 fs,a=wavfile.read(P/(tag+'_right.wav'));return float(np.std(sosfiltfilt(butter(4,[180,1000],btype='bandpass',fs=fs,output='sos'),a.astype(float)/2**31)[5*fs:26*fs]))
try:
 assert subprocess.run(['pgrep','-x','paplay'],capture_output=True).returncode==1
 assert 'version=0x414e4333 (ok)' in run(TOOL+' status'+flags,'initial_status')[1]
 assert not run('pgrep -x kr260_anc_tool || true','idle')[1].strip()
 run('mkdir -p '+BASE+'; chown ubuntu:ubuntu '+BASE,'mkdir');s=c.open_sftp()
 for f in ('full.hex','full_on.manifest'):s.put(str(OLD/f),BASE+'/'+f)
 s.put(str(P/'guard_capture.py'),BASE+'/guard_capture.py')
 # Stimulus: fresh seeded Gaussian noise, band-limited, non-repeating over 40 s.
 FSS=48000;n=40*FSS;rng=np.random.default_rng(SEED)
 x=sosfilt(butter(4,[180,1000],btype='bandpass',fs=FSS,output='sos'),rng.standard_normal(n+FSS))[FSS:]
 scale=.04/max(abs(x));x*=scale;x[:4800]*=np.linspace(0,1,4800);x[-4800:]*=np.linspace(1,0,4800)
 stim=P/'random_noise_stimulus.wav';wavfile.write(stim,FSS,np.rint(x*32767).astype(np.int16))
 (P/'stimuli.json').write_text(json.dumps({'name':'random_noise','seed':SEED,'band_hz':[180,1000],'filter':'butter4 bandpass, 1 s settle discarded','fs':FSS,'seconds':40,'peak_fs':.04,'rms_fs':float(np.std(x)),'sha256':hashlib.sha256(stim.read_bytes()).hexdigest()},indent=2)+'\n')
 for label in ('identify_a','identify_b'):
  print('CALIBRATION',label,flush=True)
  r=capture(label,TOOL+' identify-record -t 20 -g 131072 -l 65536')
  r['valid']=r['exit_code']==0 and r['markers'].get('capture_valid')=='1' and r['markers'].get('transport_valid')=='1' and not r['guard']['tripped'] and max(r['raw_peaks'].values())<.8
  results['calibration'][label]=r;save();assert r['valid'],r
  s.get(BASE+'/'+label+'_shat.hex',str(P/(label+'_shat.hex')))
 a,b=[np.array([int(w,16) for w in (P/(l+'_shat.hex')).read_text().split()]) for l in ('identify_a','identify_b')]
 a=np.where(a>=2**23,a-2**24,a).astype(float);b=np.where(b>=2**23,b-2**24,b).astype(float)
 assert np.any(b);results['calibration']['repeatability']={'tap_correlation':float(np.corrcoef(a,b)[0,1]),'relative_l2':float(np.linalg.norm(a-b)/np.linalg.norm(b))};save()
 print('SHAT repeatability',results['calibration']['repeatability'],flush=True)
 sink=subprocess.check_output(['pactl','get-default-sink'],text=True).strip();results['sink']=sink
 for rep in range(2):
  cores=['reference','fxlms','engine'];cores=cores[rep:]+cores[:rep]
  if rep:cores=cores[::-1]
  sched=['off0'];[sched.extend([cc,'off'+str(i+1)]) for i,cc in enumerate(cores)]
  results.setdefault('schedule',{})['r'+str(rep+1)]=sched
  for core in sched:
   if core in results['disabled']:continue
   label='noise_r'+str(rep+1)+'_'+core
   if core.startswith('off'):cmd=TOOL+' live-record -s '+BASE+'/identify_b_shat.hex -g 0'
   elif core=='reference':cmd=TOOL+' reference-record --coef-manifest '+BASE+'/full_on.manifest -s '+BASE+'/full.hex -g 8388607'
   else:cmd=TOOL+' '+('engine-record' if core=='engine' else 'live-record')+' -s '+BASE+'/identify_b_shat.hex -g '+str(131072 if core=='engine' else -131072)+' --engine-id-gain 0.015625 --engine-id-err-gain '+str(ERR_GAIN)
   cmd+=' -t 24 -l 65536'
   checks=[];stop.clear();player=subprocess.Popen(['paplay','--device='+sink,'--volume=65536',str(stim)]);time.sleep(.5);subprocess.run(['pactl','set-sink-volume',sink,'50%'],check=True);subprocess.run(['pactl','set-sink-mute',sink,'0'],check=True);time.sleep(.5)
   def monitor():
    while not stop.is_set():checks.append(subprocess.check_output(['pactl','get-sink-volume',sink],text=True));stop.wait(.5)
   mon=threading.Thread(target=monitor);mon.start();print('CAPTURE',label,flush=True)
   try:r=capture(label,cmd);r['playback_alive_at_completion']=player.poll() is None
   finally:endplay()
   r['volume_checks']=checks;r['volume_stable']=bool(checks) and all('50%' in q for q in checks);r['valid'] &= r['volume_stable'] and r['playback_alive_at_completion'];results['runs'][label]=r;save()
   print(label,'VALID' if r['valid'] else 'INVALID',r['raw_peaks'],flush=True)
   if not r['valid']:
    assert not core.startswith('off'),'Baseline failure stops experiment'
    results['disabled'][core]='Failed guarded capture '+label;save();continue
   if not core.startswith('off'):
    prev=sched[sched.index(core)-1];reduction=20*np.log10(band_level('noise_r'+str(rep+1)+'_'+prev)/band_level(label))
    r['preliminary_band_reduction_db']=float(reduction);save();print('PRELIMINARY_DB',label,reduction,flush=True)
    if reduction < -3:results['disabled'][core]='Error band grew >3 dB in '+label;save()
 results['complete']=True
finally:
 endplay()
 code='import mmap,struct;f=open('+repr(D['register_uio'])+',"r+b",buffering=0);m=mmap.mmap(f.fileno(),4096);struct.pack_into("<I",m,16,0);struct.pack_into("<I",m,20,1);print({str(a):struct.unpack_from("<I",m,a)[0] for a in (16,20,0x68,152,156)})'
 run('python3 -c '+shlex.quote(code),'final_mute');save();c.close()
