import paramiko,re,shlex,time,json,wave,math
from pathlib import Path
repo=Path('/data/github/fxlms');out=repo/'lab/results'/(time.strftime('%Y-%m-%d_%H%M%S')+'_synchronized_path_probe');out.mkdir();(out/'run_probe.py').write_text(Path(__file__).read_text());print('OUTPUT',out,flush=True)
pw=re.search(r'`ubuntu`/`([^`]+)`',(repo/'AGENTS.md').read_text()).group(1)
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.1.138',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)
def run(cmd,name):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd),timeout=55);i.write(pw+'\n');i.flush();txt=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();(out/(name+'.log')).write_text(txt);print(name,txt,flush=True)
 if rc:raise RuntimeError((name,rc))
 return txt
remote='/home/ubuntu/kr260_axil_dma/'+out.name;run('mkdir -p '+remote+' && chown ubuntu:ubuntu '+remote,'mkdir');tool='/home/ubuntu/kr260_axil_dma/rec2_test/kr260_anc_tool';flags=' -r /dev/uio6 -u /dev/uio5 --ref-gain 0.5 --err-gain 0.5';assert 'record_caps=0x52454332' in run(tool+' status'+flags,'before');s=c.open_sftp()
run(tool+' record -n 72000 -o '+remote+'/background -B 24'+flags,'background')
for side in ('left','right'):s.get(remote+'/background_'+side,str(out/('background_'+side+'.wav')))
for n in range(1,4):
 name='probe_'+str(n);fs=24000;data=bytearray()
 # Silence, 300 Hz and 440 Hz bursts, each with 50 ms fades. Identical DAC channels.
 for k in range(9*fs):
  t=k/fs;v=0
  for start,f in [(1,300),(5,440)]:
   u=t-start
   if 0<=u<3:v=round(8388607*.06*min(1,u/.05,(3-u)/.05)*math.sin(2*math.pi*f*u))
  b=v.to_bytes(3,'little',signed=True);data.extend(b+b)
 with wave.open(str(out/(name+'.wav')),'wb') as w:w.setnchannels(2);w.setsampwidth(3);w.setframerate(fs);w.writeframes(data)
 s.put(str(out/(name+'.wav')),remote+'/'+name+'.wav')
 run(tool+' wav-loopback -i '+remote+'/'+name+'.wav -o '+remote+'/'+name+' -B 24'+flags,name)
 run(tool+' status'+flags,name+'_status')
 for side in ('left','right'):s.get(remote+'/'+name+'_'+side,str(out/(name+'_'+side+'.wav')))
 # Stop immediately if either ADC clipped at the established 6% probe level.
 for side in ('left','right'):
  with wave.open(str(out/(name+'_'+side+'.wav')),'rb') as w:raw=w.readframes(w.getnframes())
  v=[int.from_bytes(raw[i:i+3],'little',signed=True) for i in range(0,len(raw),3)]
  assert max(v)<8388607 and min(v)>-8388608, 'ADC clipping: '+side
for n in range(1,4):
 name='shat_'+str(n);log=run(tool+' identify -t 30 -g 7549747 -o '+remote+'/'+name+'.hex'+flags,name)
 assert not any(int(v,16) for v in re.findall(r'live_faults=0x([0-9a-fA-F]+)',log))
 s.get(remote+'/'+name+'.hex',str(out/(name+'.hex')))
run(tool+' status'+flags,'after');s.close();c.close();(out/'metadata.json').write_text(json.dumps(dict(board='192.168.1.138',left='DAC line-level reference',right='err_mic',probe_peak=.06,id_gain_q23=7549747,err_gain=.5,ref_gain=.5,remote=remote),indent=2));print('DONE',flush=True)
