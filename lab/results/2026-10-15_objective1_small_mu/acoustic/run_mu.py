"""Bounded FXE3 anc-engine output-gain comparison; stop on guards, clipping, or >3 dB error growth.

Filtered TCAR; each gain trial has a matched 30-second ANC-off replay.
Host 75% is applied AFTER stream startup and checked during capture. Only the gains explicitly listed in plan.json are tested. Failed runs and raw markers are retained. Resume skips
completed trials; stop conditions require inspection, not automatic retries.
"""
import os
for k in ('OPENSSL_CONF','OPENSSL_ENGINES','OPENSSL_MODULES'):os.environ.pop(k,None)
import hashlib,json,re,shlex,subprocess,threading,time,wave,sys
from pathlib import Path
import numpy as np
from scipy.io import wavfile
from scipy.signal import welch
import paramiko
P=Path(__file__).resolve().parent;ROOT=P.parents[3];CAL=P.parent/'calibration'
FS=24000;TOOL='/home/ubuntu/kr260_axil_dma/engine3_test/kr260_anc_tool'
job_name=sys.argv[sys.argv.index('--job')+1]
selected=next(j for j in json.loads((P/'plan.json').read_text()) if j['name']==job_name)
objective=selected['objective']
TOOL='/home/ubuntu/kr260_axil_dma/'+('engine3_test' if objective==0 else 'engine3_obj1_test')+'/kr260_anc_tool'
resume='--resume' in sys.argv
assert resume or not (P/'summary.json').exists(),'Use fresh result directory'
report=json.loads((P/'summary.json').read_text()) if resume else dict(trials=[],remote='/home/ubuntu/kr260_axil_dma/tcar_objective1_small_mu_'+time.strftime('%Y%m%d_%H%M%S'),image='FXE3',baseline_gain_q23=131072,objective=1,limiter_q23=65536,ref_gain=.5,err_gain=.5,plan='Objective-1 small-mu sweep with fixed gain 131072, matched 30-second OFF replay per trial, final 8 seconds scored',performance_targets='Matched TCAR 180-1000 Hz >=1 dB reduction; 4-12 kHz growth <=1 dB. Validity independent of performance. Stop on >3 dB total error growth.')
report['complete']=False
remote=report['remote'];pw=re.search(r'`ubuntu`/`([^`]+)`',(ROOT/'AGENTS.md').read_text())[1]
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.2.226',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)
player=None;watch=None;done=threading.Event();volume_events=[]
def run(cmd,label,root=False,allowed=(0,)):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd) if root else cmd,timeout=60)
 if root:i.write(pw+'\n');i.flush()
 data=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status()
 (P/(label+'.txt')).write_text(data)
 if rc not in allowed:raise RuntimeError(label+': '+data[-1500:])
 return data,rc

def save():(P/'summary.json').write_text(json.dumps(report,indent=2)+'\n')
def read(path):
 fs,v=wavfile.read(path);assert fs==FS and v.ndim==1
 return v.astype(float)/(1<<(v.dtype.itemsize*8-1))
def metrics(v):
 f,p=welch(v,FS,nperseg=FS)
 out=dict(ac_rms=float(np.std(v)),peak=float(abs(v).max()),clipped=int((abs(v)>=.9999).sum()))
 tones=np.zeros(len(f),bool)
 for hz in (200,300,440,500,600):
  mask=abs(f-hz)<=5;tones|=mask;out[str(hz)+'hz']=float(np.sqrt(p[mask].sum()))
 band=(f>=180)&(f<=1000)
 for name,mask in [('injected',band),('noise_only',band),('low_band',(f>=180)&(f<=300)),('high',f>=4000)]:out[name]=float(np.sqrt(p[mask].sum()))
 return out

def monitor():
 while not done.wait(.4):
  v=subprocess.check_output(['pactl','get-sink-volume',sink],text=True)
  if '75%' not in v:volume_events.append(dict(time=time.time(),volume=v))

try:
 apps=run('xmutil listapps','apps_'+job_name,True)[0]
 expected='kr260_axil_dma_engine3'+('_obj1' if objective else '')
 assert any(line.split() and line.split()[0]==expected and line.split()[-1].rstrip(',')=='0' for line in apps.splitlines()),apps
 assert not run('pgrep -x kr260_anc_tool || true','idle')[0].strip()
 assert subprocess.run(['pgrep','-x','paplay'],capture_output=True).returncode==1
 names=run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done','uio')[0]
 dev={v.split(maxsplit=1)[1]:'/dev/'+v.split('/')[4] for v in names.splitlines()}
 flags=' -r '+dev['kr260_axil_regs']+' -u '+dev['dma']+' --ref-gain 0.5 --err-gain 0.5'
 assert 'version=0x46584533 (ok)' in run(TOOL+' status'+flags,'status_before',True)[0]
 run('mkdir -p '+remote,'mkdir');s=c.open_sftp()
 for file in ('error_shat.hex',):
  s.put(str(CAL/file),remote+'/'+file)
 s.put(str(P/'guard_capture.py'),remote+'/guard.py')
 sink=subprocess.check_output(['pactl','get-default-sink'],text=True).strip();assert sink=='alsa_output.pci-0000_00_1f.3.analog-stereo'
 assert subprocess.check_output(['pactl','get-sink-mute',sink],text=True).strip().endswith('no')
 for job in (selected,):
  stimulus=job['stimulus'];wav=P/(stimulus+'.wav');assert wav.exists()
  for rep in (job['repetition']-1,):
   for core in ('engine',):
    mu=job['mu'];name=job['name']
    if any(t['name']==name for t in report['trials']):continue
    print('START',name,flush=True);volume_events=[];done.clear()
    player=subprocess.Popen(['paplay','--device='+sink,'--volume=65536',str(wav)]);time.sleep(.5)
    subprocess.run(['pactl','set-sink-volume',sink,'75%'],check=True);time.sleep(1.5)
    (P/(name+'_volume.txt')).write_text(subprocess.check_output(['pactl','get-sink-volume',sink],text=True))
    watch=threading.Thread(target=monitor);watch.start()
    prefix=remote+'/'+name
    run(TOOL+' record -n 24000 -B 24 -o '+prefix+'_preflight'+flags,name+'_preflight',True)
    pre={}
    for side in ('left','right'):
     s.get(prefix+'_preflight_'+side,str(P/(name+'_preflight_'+side+'.wav')));pre[side]=metrics(read(P/(name+'_preflight_'+side+'.wav')))
    assert all(v['clipped']==0 and v['peak']<.8 and v['injected']>.0003 for v in pre.values()),pre
    # Matched full-length OFF capture using identical playback start sequence.
    run(TOOL+' record -n 720000 -B 24 -o '+prefix+'_off'+flags,name+'_off_capture',True)
    off={}
    for side in ('left','right'):
     s.get(prefix+'_off_'+side,str(P/(name+'_off_'+side+'.wav')));off[side]=read(P/(name+'_off_'+side+'.wav'))
    assert player.poll() is None
    player.terminate();player.wait(timeout=5);player=None;done.set();watch.join();watch=None
    assert not volume_events and all(metrics(v)['clipped']==0 for v in off.values()),'Invalid OFF baseline'
    done.clear();player=subprocess.Popen(['paplay','--device='+sink,'--volume=65536',str(wav)]);time.sleep(.5)
    subprocess.run(['pactl','set-sink-volume',sink,'75%'],check=True);time.sleep(1.5)
    watch=threading.Thread(target=monitor);watch.start()
    run(TOOL+' record -n 24000 -B 24 -o '+prefix+'_on_preflight'+flags,name+'_on_preflight',True)
    # Match baseline transfer overhead before beginning the scored capture.
    for side in ('left','right'):
     s.get(prefix+'_on_preflight_'+side,str(P/(name+'_on_preflight_'+side+'.wav')))
     assert metrics(read(P/(name+'_on_preflight_'+side+'.wav')))['peak']<.8
    seconds=24
    cmd=TOOL+(' live-record -s '+remote+'/error_shat.hex' if core=='fxlms' else ' engine-record -s '+remote+'/error_shat.hex --engine-id-gain 0.03125 --engine-id-err-gain 0.5 --engine-mu '+str(mu) if core=='engine' else ' aurras-record -s '+remote+'/aurras_750.hex --coef-manifest '+remote+'/aurras_750.manifest')
    gain=job['gain_q23']
    cmd+=f' -t {seconds} -g {gain} -l 65536 -o '+prefix+flags
    output,rc=run('python3 '+remote+'/guard.py --uio '+dev['kr260_axil_regs']+' --report '+prefix+'_guard.json --dac-limit 58982 -- '+cmd,name+'_capture',True,allowed=(0,3,4))
    assert player.poll() is None
    player.terminate();player.wait(timeout=5);player=None;done.set();watch.join();watch=None
    for suffix in ('left.wav','right.wav','markers.txt','markers.bin','guard.json'):
     s.get(prefix+'_'+suffix,str(P/(name+'_'+suffix)))
    m=dict(v.split('=',1) for v in (P/(name+'_markers.txt')).read_text().splitlines());guard=json.loads((P/(name+'_guard.json')).read_text())
    channels={side:read(P/(name+'_'+side+'.wav')) for side in ('left','right')}
    t=dict(name=name,objective=objective,mu=mu,phase=job['phase'],stimulus=stimulus,core=core,gain_q23=gain,repetition=rep+1,seconds=seconds,exit_code=rc,markers=m,guard=guard,preflight=pre,host_volume_events=volume_events,channels={k:metrics(v) for k,v in channels.items()},stimulus_sha256=hashlib.sha256(wav.read_bytes()).hexdigest())
    valid=rc==0 and m['capture_valid']=='1' and not guard['tripped'] and not volume_events and all(v['clipped']==0 for v in t['channels'].values())
    t['valid']=valid
    if valid:
     a,b=int(m['anc_first_frame']),int(m['anc_last_frame']);ranges={'before':(a-60000,a-12000),'early':(a+24000,a+72000),'late':(b-192000,b),'after':(b+12000,b+60000)}
     t['windows']={label:{side:metrics(v[i:j]) for side,v in channels.items()} for label,(i,j) in ranges.items()}
     db=lambda v,w:float(20*np.log10(max(v,1e-20)/max(w,1e-20)))
     t['reduction_db']={key:db(t['windows']['before']['right'][key],t['windows']['late']['right'][key]) for key in ('ac_rms','200hz','300hz','440hz','500hz','600hz','injected','noise_only','high')}
     t['matched_off_late']={side:metrics(v[b-192000:b]) for side,v in off.items()}
     keys=('ac_rms','injected','low_band','high')
     t['matched_reduction_db']={key:db(t['matched_off_late']['right'][key],t['windows']['late']['right'][key]) for key in keys}
     t['matched_reference_change_db']={key:db(t['matched_off_late']['left'][key],t['windows']['late']['left'][key]) for key in keys}
     target=t['matched_reduction_db']['injected']>=1
     t['performance_pass']=target and t['matched_reduction_db']['high']>=-1
    report['trials'].append(t);save();print('DONE',name,'valid',valid,t.get('matched_reduction_db',{}),flush=True)
    assert valid,'Guard/clipping/volume/transport stop: inspect preserved evidence'
    assert all(int(m[k])==0 for k in ('engine_sat_out','engine_sat_aux','engine_w_clamps','engine_guard_limiter_count')), 'Saturation/clamping/limiter stop: inspect before increasing mu'
    assert t['matched_reduction_db']['ac_rms']>=-3,'Error growth stop: >3 dB'
 report['complete']=len(report['trials'])==4
finally:
 done.set()
 if watch:watch.join(timeout=2)
 if player and player.poll() is None:player.terminate();player.wait(timeout=5)
 if 'dev' in globals():
  code='import mmap,struct;f=open('+repr(dev['kr260_axil_regs'])+',"r+b",buffering=0);m=mmap.mmap(f.fileno(),4096);struct.pack_into("<I",m,0x10,0);struct.pack_into("<I",m,0x14,1);print([struct.unpack_from("<I",m,a)[0] for a in (8,16,20)])'
  report['final_controls']=run('python3 -c '+shlex.quote(code),'final_controls',True)[0]
 save();c.close()
