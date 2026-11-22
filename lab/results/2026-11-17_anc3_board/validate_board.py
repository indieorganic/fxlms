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
 for label,secs,algorithm in [('reference_short',1,'reference-record'),('reference_long',24,'reference-record'),('fxlms_short',1,'live-record'),('engine_short',1,'engine-record'),('engine_long',24,'engine-record')]:
  print('SILENT_CAPTURE',label,flush=True)
  source=ROOT/'lab/results/2026-11-12_reference_only_real_noise/full.hex'
  s.put(str(ROOT/'lab/results/2026-11-12_reference_only_real_noise/full_off.manifest'),BASE+'/full_off.manifest')
  s.put(str(source),BASE+'/capture_shat.hex')
  if algorithm=='reference-record':
   opts=' --coef-manifest '+BASE+'/full_off.manifest -s '+BASE+'/capture_shat.hex --trace-three'
  else:
   opts=' -s '+vectors+'shat_final_q23_hex.txt --engine-id-gain 0.03125 --engine-id-err-gain 0.5'
   opts+=' --trace-three' if algorithm=='live-record' else ' --trace-dac-error'
  out=run(TOOL+' '+algorithm+opts+' -t '+str(secs)+' -g 0 -l 65536 -o '+BASE+'/'+label+flags,label)
  suffixes=('left.wav','right.wav','dac.wav','trace.bin','markers.txt','markers.bin') if algorithm!='engine-record' else ('left.wav','right.wav','markers.txt','markers.bin')
  for suffix in suffixes:s.get(BASE+'/'+label+'_'+suffix,str(P/(label+'_'+suffix)))
  m=dict(l.split('=',1) for l in (P/(label+'_markers.txt')).read_text().splitlines());assert m['capture_valid']=='1' and m['transport_valid']=='1' and m['markers_valid']=='1'
  assert m['live_faults']=='0' and m['guard_trip']=='0'
  fs,dac=wavfile.read(P/(label+('_left.wav' if algorithm=='engine-record' else '_dac.wav')));assert not np.any(dac)
  if algorithm=='engine-record':
   assert m['engine_guard_trip']=='0'
   assert abs(int(m['engine_samples'])-secs*24000)<100
  else:
   import sys
   sys.path.insert(0,str(ROOT/'lab/scripts/host_scripts'))
   from decode_three_signal import decode
   decode(P/(label+'_trace.bin'),P/(label+'_markers.txt'),P/(label+'_decoded'))
  results[label]={'markers':m,'frames':len(dac),'dac_all_zero':True}
  (P/'silent_validation.json').write_text(json.dumps(results,indent=2)+'\n')
  print(label,'PASS',len(dac),'frames',flush=True)
 assert 'live_faults=0x0' in run(TOOL+' status'+flags,'validation_status')
 print('ANC3_BOARD_VALIDATION_PASS',flush=True)

finally:
 code='import mmap,struct;f=open('+repr(D['register_uio'])+',"r+b",buffering=0);m=mmap.mmap(f.fileno(),4096);struct.pack_into("<I",m,16,0);struct.pack_into("<I",m,20,1)'
 run('python3 -c '+shlex.quote(code),'measurement_mute');(P/'silent_validation.json').write_text(json.dumps(results,indent=2)+'\n');c.close()
