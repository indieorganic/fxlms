import paramiko,re,shlex,json,wave,time,hashlib
from pathlib import Path
repo=Path(__file__).resolve().parents[3];out=Path(__file__).resolve().parent
pw=re.search(r'`ubuntu`/`([^`]+)`',(repo/'AGENTS.md').read_text()).group(1)
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.1.138',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15);c.get_transport().set_keepalive(10)
def run(cmd,label,root=False,timeout=90):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd) if root else cmd,timeout=timeout)
 if root:i.write(pw+'\n');i.flush()
 txt=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();(out/(label+'.log')).write_text(txt);print(label,txt,flush=True)
 if rc:raise RuntimeError((label,rc))
 return txt
try:
 assert run('hostname','hostname').strip()=='kria'
 run('if pgrep -x kr260_anc_tool; then exit 1; fi','idle')
 names=run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done','validation_uio')
 devices={line.split(maxsplit=1)[1]:'/dev/'+line.split('/')[4] for line in names.splitlines()}
 flags=' -r '+devices['kr260_axil_regs']+' -u '+devices['dma']+' --ref-gain 0.5 --err-gain 0.5'
 base='/home/ubuntu/kr260_axil_dma/drain_test';tool=base+'/kr260_anc_tool'
 s=c.open_sftp();v=base+'/phase4_data/';run('mkdir -p '+v,'vectors_mkdir')
 files=[('-k','shat_final_q23_hex'),('-p','s_true_q23_int'),('-x','x_q23_int'),('-d','d_q23_int'),('-y','y_q23_int'),('-e','e_q23_int')]
 for _,name in files:s.put(str(repo/'matlab/matlab_out_bittrue_fixed_v2_24k'/(name+'.txt')),v+name+'.txt')
 args=' '.join(f+' '+v+n+'.txt' for f,n in files)
 assert 'PHASE4_CLOSED_LOOP: PASS' in run(tool+' phase4 '+args+flags,'phase4',True)
 report={'board':'192.168.1.138','app':'kr260_axil_dma_drain','short_live_captures':[],'output_gain':0,'note':'Zero-output transport validation; not acoustic attenuation'}
 for i in range(21):
  seconds=24 if i==20 else 1
  name='live30' if i==20 else 'live_short_'+str(i+1)
  text=run(tool+' live-record -t '+str(seconds)+' -s '+v+'shat_final_q23_hex.txt -o '+base+'/'+name+' -g 0'+flags,name,True)
  expected=(seconds+6)*24000
  assert 'Captured '+str(expected)+' stereo frames' in text
  status=run(tool+' status'+flags,name+'_status',True)
  assert 'live_faults=0x0' in status and 'wav_record_ovf=0' in status and 'capture_drop_count=0' in status
  s.get(base+'/'+name+'_markers.txt',str(out/(name+'_markers.txt')))
  markers=dict(line.split('=',1) for line in (out/(name+'_markers.txt')).read_text().splitlines())
  assert int(markers['frames'])==expected and 0<int(markers['anc_first_frame'])<int(markers['anc_last_frame'])<expected-1
  if i in (0,19,20):
   for side in ('left','right'):
    target=out/(name+'_'+side+'.wav');s.get(base+'/'+name+'_'+side+'.wav',str(target))
    with wave.open(str(target)) as w:assert w.getnframes()==expected and w.getframerate()==24000
  if i<20:report['short_live_captures'].append(name)
  else:report['long_live_capture']=name
  (out/'hardware_validation.json').write_text(json.dumps(report,indent=2)+'\n')
 report['result']='PASS';report['phase4']='bit-exact PASS'
 (out/'hardware_validation.json').write_text(json.dumps(report,indent=2)+'\n')
 print('MODE_DRAIN_HARDWARE_PASS',flush=True)
finally:c.close()
