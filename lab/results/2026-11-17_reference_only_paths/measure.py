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
D=json.loads((P/'deployment.json').read_text());TOOL=D['tool'];BASE=TOOL.rsplit('/',1)[0]+'/reference_improvement_20261117';flags=' -r '+D['register_uio']+' -u '+D['dma_uio']+' --ref-gain 0.5 --err-gain 0.5';results={}
try:
 assert subprocess.run(['pgrep','-x','paplay'],capture_output=True).returncode==1
 run('mkdir -p '+BASE+'; chown ubuntu:ubuntu '+BASE,'calibration_mkdir')
 s=c.open_sftp();vectors=BASE+'/phase4_data/';run('mkdir -p '+vectors+'; chown ubuntu:ubuntu '+vectors,'vectors_mkdir')
 items=(("-k","shat_final_q23_hex"),("-p","s_true_q23_int"),("-x","x_q23_int"),("-d","d_q23_int"),("-y","y_q23_int"),("-e","e_q23_int"))
 for _,n in items:s.put(str(ROOT/'matlab/matlab_out_bittrue_fixed_v2_24k'/(n+'.txt')),vectors+n+'.txt')
 assert 'PHASE4_CLOSED_LOOP: PASS' in run(TOOL+' phase4 '+' '.join(f+' '+vectors+n+'.txt' for f,n in items)+flags,'phase4')
 for label,gain,ref in [('delay_error',131072,False),('delay_error_repeat',131072,False),('delay_error_half',65536,False),('delay_reference',131072,True),('delay_reference_repeat',131072,True),('delay_reference_third',131072,True),('delay_reference_fourth',131072,True)]:
  print('MEASURE',label,flush=True)
  option=' --trace-dac-reference --id-reference' if ref else ' --trace-dac-error'
  out=run(TOOL+' identify-record -t 24 -g '+str(gain)+' -l 65536 -o '+BASE+'/'+label+flags+option,label)
  assert 'ID_RECORD_PASS' in out
  for suffix in ('left.wav','right.wav','markers.txt','markers.bin','shat.hex'):s.get(BASE+'/'+label+'_'+suffix,str(P/(label+'_'+suffix)))
  m=dict(l.split('=',1) for l in (P/(label+'_markers.txt')).read_text().splitlines())
  assert m['capture_valid']=='1' and m['transport_valid']=='1' and m['live_faults']=='0'
  assert m['capture_layout']==('FXD2_DAC_COMMAND_REFERENCE_V1' if ref else 'FXD2_DAC_COMMAND_ERROR_V1')
  stats={}
  for side in ('left','right'):
   fs,x=wavfile.read(P/(label+'_'+side+'.wav'));x=x.astype(float)/2147483648;stats[side]={'peak':float(max(abs(x))),'rms':float(np.std(x[4*fs:22*fs]))};assert max(abs(x))<.8
  results[label]={'gain':gain,'stats':stats,'markers':m};print(json.dumps(stats),flush=True)
finally:
 code='import mmap,struct;f=open('+repr(D['register_uio'])+',"r+b",buffering=0);m=mmap.mmap(f.fileno(),4096);struct.pack_into("<I",m,16,0);struct.pack_into("<I",m,20,1)'
 run('python3 -c '+shlex.quote(code),'measurement_mute');(P/'measurements.json').write_text(json.dumps(results,indent=2)+'\n');c.close()
