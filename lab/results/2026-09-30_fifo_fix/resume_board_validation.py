import paramiko,re,shlex,time,hashlib,json,wave,struct,math
from pathlib import Path
repo=Path(__file__).resolve().parents[3]
result=repo/'lab/results/2026-09-30_fifo_fix';result.mkdir(exist_ok=True)
bit=repo/'kr260_dma/fpga/app_axil_dma_rec2/kr260_axil_dma_top.bit.bin'
manifest=json.loads((result/'build_manifest.json').read_text())
assert hashlib.sha256(bit.read_bytes()).hexdigest()==manifest['bitstream_sha256']
pw=re.search(r'`ubuntu`/`([^`]+)`',(repo/'AGENTS.md').read_text()).group(1)
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.1.138',username='ubuntu',password=pw,allow_agent=False,look_for_keys=False,timeout=15);c.get_transport().set_keepalive(15)
def run(cmd,root=False,timeout=120):
 print('RUN',cmd,flush=True)
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd) if root else cmd,timeout=timeout)
 if root:i.write(pw+'\n');i.flush()
 out=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();print(out,flush=True)
 if rc:raise RuntimeError(f'rc={rc}: {cmd}')
 return out
base='/home/ubuntu/kr260_axil_dma/rec2_test'; app='kr260_axil_dma_rec2'
s=c.open_sftp();regs='/dev/uio6';dma='/dev/uio5'
flags=' -r '+regs+' -u '+dma+' --ref-gain 0.5 --err-gain 0.5';tool=base+'/kr260_anc_tool'
v=base+'/phase4_data/';sha=hashlib.sha256(bit.read_bytes()).hexdigest()
def test(name,args,check=None,timeout=120):
 out=run(tool+' '+args+flags,True,timeout);(result/(name+'.log')).write_text(out)
 if check:assert check in out,(name,out)
 return out
test('retry_initial_status','status')
for trial in (2,3):
 name='live30_'+str(trial)
 test(name,'live-record -t 24 -s '+v+'shat_final_q23_hex.txt -o '+base+'/'+name+' -g 0','Captured 720000 stereo frames')
 out=test(name+'_status','status');assert 'wav_record_ovf=0' in out and 'live_faults=0x0' in out
 for suffix in ('_left.wav','_right.wav','_markers.txt'):s.get(base+'/'+name+suffix,str(result/(name+suffix)))
 for side in ('left','right'):
  with wave.open(str(result/(name+'_'+side+'.wav'))) as w:assert w.getnframes()==720000 and w.getframerate()==24000 and w.getnchannels()==1
 markers=dict(line.split('=') for line in (result/(name+'_markers.txt')).read_text().splitlines())
 assert 0<int(markers['anc_first_frame'])<int(markers['anc_last_frame'])<719999
# ANC loopback transport at reduced gain avoids acoustic feedback at unity.
test('loopback','loopback -t 2 -g 83886','live_faults=0x0')
test('play','play -i '+base+'/tone_quiet.wav')
test('wav_loopback','wav-loopback -i '+base+'/tone_quiet.wav -o '+base+'/wavloop.wav')
assert 'wav_record_ovf=0' in test('final_status','status')
for side in ('left','right'):s.get(base+'/wavloop_'+side+'.wav',str(result/('wavloop_'+side+'.wav')))
# Promote only after all checks; retain a matched original image/tool backup.
backup='/home/ubuntu/kr260_axil_dma/backup_pre_rec2_20260930'
run('if [ ! -e '+backup+'/kr260_anc_tool ]; then mkdir -p '+backup+'/firmware; cp -a /lib/firmware/xilinx/kr260_axil_dma/. '+backup+'/firmware/; cp /home/ubuntu/kr260_axil_dma/kr260_anc_tool /home/ubuntu/kr260_axil_dma/kr260_anc_tool.c '+backup+'/; fi',True)
run('xmutil unloadapp',True)
run('cp '+base+'/app/kr260_axil_dma_top.bit.bin '+base+'/app/kr260_axil_dma_top.dtbo '+base+'/app/shell.json /lib/firmware/xilinx/kr260_axil_dma/',True)
run('cp '+base+'/kr260_anc_tool '+base+'/kr260_anc_tool.c /home/ubuntu/kr260_axil_dma/',True)
run('xmutil loadapp kr260_axil_dma',True)
# UIO numbering is expected to be unchanged for the same overlay, verified below.
app='kr260_axil_dma';tool='/home/ubuntu/kr260_axil_dma/kr260_anc_tool'
assert 'record_caps=0x52454332' in test('promoted_status','status')
test('promoted_record','record -n 513 -B 24 -o '+base+'/promoted.wav','Recorded 513 frames')
assert 'wav_record_ovf=0' in test('promoted_record_status','status')
run('xmutil listapps',True)
report={'initial_live_capture_fault':'0x4; zero record overflow; see hardware_attempt1.log','board':'192.168.1.138','app':app,'tool':tool,'backup':backup,'regs':regs,'dma':dma,'bitstream_sha256':sha,'record_frames':[1,256,513,48000,720000],'stall_test':'10 x 50 ms SIGSTOP during 10 s capture','finite_end_test':'400 ms process pause across the end of 1 s capture','live_record':'2 x 30 s, ANC gain zero, continuous markers and zero faults'}
(result/'validation.json').write_text(json.dumps(report,indent=2)+'\n');print('REC2_HARDWARE_VALIDATION_PASS',json.dumps(report),flush=True)
s.close();c.close()
