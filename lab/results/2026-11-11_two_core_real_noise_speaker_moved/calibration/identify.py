"""Fresh measured error/feedback paths at selected gains; repeat error ID."""
import os
for k in ('OPENSSL_CONF','OPENSSL_MODULES','OPENSSL_ENGINES'):os.environ.pop(k,None)
import json,re,shlex,time,subprocess,hashlib
from pathlib import Path
import paramiko,numpy as np
from scipy.io import wavfile
P=Path(__file__).resolve().parent;ROOT=P.parents[3];FS=24000
assert not (P/'identification.json').exists()
pw=re.search(r'`ubuntu`/`([^`]+)`',(ROOT/'AGENTS.md').read_text())[1]
lev={'selected_input_gains':{'left':1.0,'right':0.5},'remote':'/home/ubuntu/kr260_axil_dma/speaker_moved_id_'+time.strftime('%Y%m%d_%H%M%S')}
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.2.226',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=12)
r={'identification_output_gain':.015625,'reference_input_gain':lev['selected_input_gains']['left'],'error_input_gain':lev['selected_input_gains']['right'],'paths':{}}
TOOL='/home/ubuntu/kr260_axil_dma/engine3_test/kr260_anc_tool';remote=lev['remote']
def run(cmd,label):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd),timeout=45);i.write(pw+'\n');i.flush();out=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();i.close();o.close();e.close();(P/(label+'.txt')).write_text(out);assert rc==0,(label,out);return out
try:
 assert subprocess.run(['pgrep','-x','paplay'],capture_output=True).returncode==1
 assert not run('pgrep -x kr260_anc_tool || true','id_idle').strip()
 names=run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done','id_uio');dev={v.split(maxsplit=1)[1]:'/dev/'+v.split('/')[4] for v in names.splitlines()}
 flags=' -r '+dev['kr260_axil_regs']+' -u '+dev['dma']+f" --ref-gain {r['reference_input_gain']} --err-gain {r['error_input_gain']}"
 assert 'version=0x46584533 (ok)' in run(TOOL+' status'+flags,'status_before')
 run('mkdir -p '+remote,'mkdir')
 r['remote']=remote
 s=c.open_sftp()
 for label in ('error','reference','error_repeat'):
  print('IDENTIFY',label,flush=True)
  cmd=TOOL+' identify-record -t 20 -g 131072 -l 65536 -o '+remote+'/'+label+flags
  if label=='reference':cmd+=' --id-reference'
  out=run(cmd,label+'_id');assert 'ID_RECORD_PASS' in out
  for suffix in ('left.wav','right.wav','markers.txt','shat.hex'):s.get(remote+'/'+label+'_'+suffix,str(P/(label+'_'+suffix)))
  m=dict(line.split('=',1) for line in (P/(label+'_markers.txt')).read_text().splitlines());assert m['capture_valid']=='1' and m['transport_valid']=='1' and m['live_faults']=='0'
  record={'markers':m,'channels':{},'shat_sha256':hashlib.sha256((P/(label+'_shat.hex')).read_bytes()).hexdigest()}
  for side in ('left','right'):
   fs,x=wavfile.read(P/(label+'_'+side+'.wav'));assert fs==FS;x=x.astype(float)/2147483648
   record['channels'][side]={'peak':float(max(abs(x))),'active_peak':float(max(abs(x[4*fs:22*fs]))),'active_rms':float(np.std(x[4*fs:22*fs])),'clipped':int((abs(x)>=.9999).sum())}
  r['paths'][label]=record
  assert all(v['clipped']==0 and v['peak']<.8 for v in record['channels'].values()),record
  print(label,json.dumps(record['channels']),flush=True)
 r['complete']=True
finally:
 code='import mmap,struct;f=open('+repr(dev['kr260_axil_regs'])+',"r+b",buffering=0);m=mmap.mmap(f.fileno(),4096);struct.pack_into("<I",m,16,0);struct.pack_into("<I",m,20,1)'
 run('python3 -c '+shlex.quote(code),'mute')
 r['final_status']=run(TOOL+' status'+flags,'id_final_status')
 code='import mmap,struct,json;f=open('+repr(dev['kr260_axil_regs'])+',"rb",buffering=0);m=mmap.mmap(f.fileno(),4096,access=mmap.ACCESS_READ);print(json.dumps({str(a):struct.unpack_from("<I",m,a)[0] for a in (8,16,20,152,156)}))'
 r['final_controls']=json.loads(run('python3 -c '+shlex.quote(code),'id_final_controls'));(P/'identification.json').write_text(json.dumps(r,indent=2)+'\n');c.close()
