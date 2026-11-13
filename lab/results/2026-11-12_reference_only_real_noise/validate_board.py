"""Synchronized command/mic identification, with independent repeat and level check."""
import os
for k in ('OPENSSL_CONF','OPENSSL_MODULES','OPENSSL_ENGINES'):os.environ.pop(k,None)
import json,re,shlex,subprocess
from pathlib import Path
import paramiko,numpy as np
from scipy.io import wavfile
P=Path(__file__).resolve().parent;ROOT=P.parents[2]
pw=re.search(r'`ubuntu`/`([^`]+)`',(ROOT/'AGENTS.md').read_text())[1]
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.2.226',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)
def run(cmd,label):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd),timeout=60);i.write(pw+'\n');i.flush();out=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();(P/(label+'.log')).write_text(out);assert rc==0,(label,out[-1500:]);return out
D=json.loads((P/'deployment.json').read_text());TOOL=D['tool'];BASE=TOOL.rsplit('/',1)[0];flags=' -r '+D['register_uio']+' -u '+D['dma_uio']+' --ref-gain 1 --err-gain 0.5';results={}
try:
 assert subprocess.run(['pgrep','-x','paplay'],capture_output=True).returncode==1
 s=c.open_sftp();vectors=BASE+'/phase4_data/';run('mkdir -p '+vectors+'; chown ubuntu:ubuntu '+vectors,'vectors_mkdir')
 items=(("-k","shat_final_q23_hex"),("-p","s_true_q23_int"),("-x","x_q23_int"),("-d","d_q23_int"),("-y","y_q23_int"),("-e","e_q23_int"))
 for _,n in items:s.put(str(ROOT/'matlab/matlab_out_bittrue_fixed_v2_24k'/(n+'.txt')),vectors+n+'.txt')
 assert 'PHASE4_CLOSED_LOOP: PASS' in run(TOOL+' phase4 '+' '.join(f+' '+vectors+n+'.txt' for f,n in items)+flags,'phase4')
 for label,secs in [('silent_short',1),('silent_long',24)]:
  print('SILENT_CAPTURE',label,flush=True)
  source=P/'full.hex'
  s.put(str(P/'full_off.manifest'),BASE+'/full_off.manifest')
  s.put(str(source),BASE+'/capture_shat.hex')
  out=run(TOOL+' reference-record --coef-manifest ' +BASE+'/full_off.manifest'+' -s '+BASE+'/capture_shat.hex -t '+str(secs)+' -g 0 -l 65536 --trace-three -o '+BASE+'/'+label+flags,label)
  for suffix in ('left.wav','right.wav','dac.wav','trace.bin','markers.txt','markers.bin'):s.get(BASE+'/'+label+'_'+suffix,str(P/(label+'_'+suffix)))
  m=dict(l.split('=',1) for l in (P/(label+'_markers.txt')).read_text().splitlines());assert m['capture_valid']=='1' and m['transport_valid']=='1' and m['capture_layout']=='FXD2_THREE_SIGNAL_REPLAY_V1'
  fs,dac=wavfile.read(P/(label+'_dac.wav'));assert not np.any(dac)
  results[label]={'markers':m,'frames':len(dac)}

finally:
 code='import mmap,struct;f=open('+repr(D['register_uio'])+',"r+b",buffering=0);m=mmap.mmap(f.fileno(),4096);struct.pack_into("<I",m,16,0);struct.pack_into("<I",m,20,1)'
 run('python3 -c '+shlex.quote(code),'measurement_mute');(P/'silent_validation.json').write_text(json.dumps(results,indent=2)+'\n');c.close()
