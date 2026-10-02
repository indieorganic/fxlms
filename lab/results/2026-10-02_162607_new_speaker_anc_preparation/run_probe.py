import paramiko,re,shlex,time,json,wave,math
from pathlib import Path
repo=Path('/data/github/fxlms');out=repo/'lab/results'/(time.strftime('%Y-%m-%d_%H%M%S')+'_new_speaker_anc_preparation');out.mkdir();(out/'run_probe.py').write_text(Path(__file__).read_text());print('OUTPUT',out,flush=True)
pw=re.search(r'`ubuntu`/`([^`]+)`',(repo/'AGENTS.md').read_text()).group(1)
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.1.138',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)
def run(cmd,name):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd),timeout=55);i.write(pw+'\n');i.flush();txt=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();(out/(name+'.log')).write_text(txt);print(name,txt,flush=True)
 if rc:raise RuntimeError((name,rc))
 return txt
active=run("pgrep -af '^(/home/ubuntu/.*/(kr260_anc_tool|tool)) (identify|identify-record|live|live-record|play|wav-loopback)' || true",'active_processes');assert not active.strip(), 'Another board audio operation is running'
remote='/home/ubuntu/kr260_axil_dma/'+out.name;run('mkdir -p '+remote+' && chown ubuntu:ubuntu '+remote,'mkdir');tool='/home/ubuntu/kr260_axil_dma/rec2_test/kr260_anc_tool';flags=' -r /dev/uio6 -u /dev/uio5 --ref-gain 0.5 --err-gain 0.5';assert 'record_caps=0x52454332' in run(tool+' status'+flags,'before');s=c.open_sftp()
run(tool+' record -n 72000 -o '+remote+'/background -B 24'+flags,'background')
for side in ('left','right'):s.get(remote+'/background_'+side,str(out/('background_'+side+'.wav')))
s.put(str(repo/'kr260_dma/sw/kr260_anc_tool.c'),remote+'/kr260_anc_tool.c')
run('gcc -O2 -Wall -Wextra -o '+remote+'/kr260_anc_tool '+remote+'/kr260_anc_tool.c -lm -lpthread','compile')
tool=remote+'/kr260_anc_tool'
assert 'SELFTEST_PASS' in run(tool+' selftest'+flags,'selftest')
for n in range(1,2):
 name='id_'+str(n)
 log=run(tool+' identify-record -t 20 -g 4194304 -o '+remote+'/'+name+flags,name)
 assert 'ID_RECORD_PASS' in log
 for suffix in ['left.wav','right.wav','shat.hex','markers.txt']:
  s.get(remote+'/'+name+'_'+suffix,str(out/(name+'_'+suffix)))
run(tool+' status'+flags,'after');s.close();c.close();(out/'metadata.json').write_text(json.dumps(dict(board='192.168.1.138',left='DAC line-level reference',right='err_mic',identification_seconds=20,baseline_seconds=3,after_seconds=3,repetitions=1,id_gain_q23=4194304,err_gain=.5,ref_gain=.5,remote=remote),indent=2));print('DONE',flush=True)
