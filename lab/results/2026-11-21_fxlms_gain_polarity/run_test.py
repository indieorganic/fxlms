"""FxLMS output gain/polarity check on ANC3 with interleaved ANC-off baselines.

Reuses the stimulus and identify_b_shat.hex from ../2026-11-21_anc3_random_noise/
(no new identification). Configurations: FxLMS +131072, +65536, -65536 Q23.
The original header of the source script follows.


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
TOOL=D['tool'];BASE='/home/ubuntu/kr260_anc3/fxlms_gain_20261121';ERR_GAIN=0.75;SEED=20261121;GAINS={'fxlms_p131072':131072,'fxlms_p65536':65536,'fxlms_m65536':-65536}
pw=re.search(r'`ubuntu`/`([^`]+)`',(R/'AGENTS.md').read_text())[1]
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect(D['board'],username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)
flags=' -r '+D['register_uio']+' -u '+D['dma_uio']+' --ref-gain 1 --err-gain '+str(ERR_GAIN)
player=None;stop=threading.Event();mon=None
results={'complete':False,'runs':{},'disabled':{},'calibration':{},'deployment':D,'settings':{'host_volume_percent':50,'host_pcm_peak':.04,'ref_gain':1,'err_gain':ERR_GAIN,'fxlms_gains_q23':GAINS,'limiter_q23':65536,'guard_q23':58982,'seed':SEED}}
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
 s.put(str(P/'guard_capture.py'),BASE+'/guard_capture.py')
 stim=P/'random_noise_stimulus.wav'
 s.put(str(P/'identify_b_shat.hex'),BASE+'/identify_b_shat.hex')
 results['calibration']={'reused_from':'2026-11-21_anc3_random_noise/identify_b_shat.hex'};save()
 sink=subprocess.check_output(['pactl','get-default-sink'],text=True).strip();results['sink']=sink
 for rep in range(2):
  cores=['fxlms_p131072','fxlms_p65536','fxlms_m65536']
  if rep:cores=cores[::-1]
  sched=['off0'];[sched.extend([cc,'off'+str(i+1)]) for i,cc in enumerate(cores)]
  results.setdefault('schedule',{})['r'+str(rep+1)]=sched
  for core in sched:
   if core in results['disabled']:continue
   label='noise_r'+str(rep+1)+'_'+core
   if core.startswith('off'):cmd=TOOL+' live-record -s '+BASE+'/identify_b_shat.hex -g 0'
   else:cmd=TOOL+' live-record -s '+BASE+'/identify_b_shat.hex -g '+str(GAINS[core])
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
