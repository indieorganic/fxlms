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
base='/home/ubuntu/kr260_axil_dma/rec2_test'; app='kr260_axil_dma_rec2';fw='/lib/firmware/xilinx/'+app
run('mkdir -p '+base+'/app '+base+'/phase4_data')
s=c.open_sftp()
s.put(str(bit),base+'/app/kr260_axil_dma_top.bit.bin')
for name in ['kr260_axil_dma_top.dtbo','shell.json']:s.put(str(repo/'kr260_dma/fpga/app_axil_dma_rec2'/name),base+'/app/'+name)
s.put(str(repo/'kr260_dma/sw/kr260_anc_tool.c'),base+'/kr260_anc_tool.c')
vec=repo/'matlab/matlab_out_bittrue_fixed_v2_24k'
for name in ['shat_final_q23_hex','s_true_q23_int','x_q23_int','d_q23_int','y_q23_int','e_q23_int']:s.put(str(vec/(name+'.txt')),base+'/phase4_data/'+name+'.txt')
# Quiet, short DAC transport regression; acoustic attenuation is not this test.
with wave.open(str(result/'tone_quiet.wav'),'wb') as w:
 w.setparams((1,2,24000,0,'NONE','not compressed'))
 w.writeframes(b''.join(struct.pack('<h',round(32767*.01*math.sin(2*math.pi*300*i/24000))) for i in range(24000)))
s.put(str(result/'tone_quiet.wav'),base+'/tone_quiet.wav')
run('gcc -O2 -Wall -Wextra -o '+base+'/kr260_anc_tool '+base+'/kr260_anc_tool.c -lm -lpthread')
sha=hashlib.sha256(bit.read_bytes()).hexdigest();assert sha in run('sha256sum '+base+'/app/kr260_axil_dma_top.bit.bin')
run('mkdir -p '+fw,True);run('cp '+base+'/app/kr260_axil_dma_top.bit.bin '+base+'/app/kr260_axil_dma_top.dtbo '+base+'/app/shell.json '+fw+'/',True)
run('if pgrep -x kr260_anc_tool; then exit 1; fi')
run('xmutil unloadapp',True);run('xmutil loadapp '+app,True)
names=run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done')
regs=dma=None
for line in names.splitlines():
 p,n=line.split(maxsplit=1);d='/dev/'+p.split('/')[-2]
 if n=='kr260_axil_regs':regs=d
 if n in ('dma','axi_dma_0'):dma=d
assert regs and dma
flags=' -r '+regs+' -u '+dma+' --ref-gain 0.5 --err-gain 0.5';tool=base+'/kr260_anc_tool'
def test(name,args,check=None,timeout=120):
 out=run(tool+' '+args+flags,True,timeout);(result/(name+'.log')).write_text(out)
 if check:assert check in out,(name,out)
 return out
assert 'record_caps=0x52454332' in test('initial_status','status')
test('selftest','selftest','SELFTEST_PASS')
v=base+'/phase4_data/'; args=' '.join(f+' '+v+n+'.txt' for f,n in [('-k','shat_final_q23_hex'),('-p','s_true_q23_int'),('-x','x_q23_int'),('-d','d_q23_int'),('-y','y_q23_int'),('-e','e_q23_int')])
test('phase4','phase4 '+args,'PHASE4_CLOSED_LOOP: PASS')
run('if [ ! -e /dev/udmabuf0 ]; then insmod /home/ubuntu/udmabuf/u-dma-buf.ko udmabuf0=4194304; fi',True)
for n in (1,256,513,48000,720000):
 test('record_'+str(n),'record -n '+str(n)+' -B 24 -o '+base+'/record_'+str(n)+'.wav','Recorded '+str(n)+' frames')
 out=test('record_'+str(n)+'_status','status');assert 'wav_record_ovf=0' in out
 for side in ('left','right'):
  name='record_'+str(n)+'_'+side+'.wav';s.get(base+'/'+name,str(result/name))
  with wave.open(str(result/name)) as w:assert w.getnframes()==n and w.getframerate()==24000 and w.getnchannels()==1
# Exercise scheduler stalls with the actual process, ensuring it is always resumed.
remote_stall='''import subprocess,os,signal,time,sys
p=subprocess.Popen(sys.argv[1:])
try:
 for _ in range(10):
  time.sleep(0.2)
  if p.poll() is not None:break
  os.kill(p.pid,signal.SIGSTOP)
  try:time.sleep(0.05)
  finally:os.kill(p.pid,signal.SIGCONT)
finally:
 rc=p.wait()
sys.exit(rc)
'''
(result/'stall_capture.py').write_text(remote_stall);s.put(str(result/'stall_capture.py'),base+'/stall_capture.py')
out=run('python3 '+base+'/stall_capture.py '+tool+' record -n 240000 -B 24 -o '+base+'/stall.wav'+flags,True)
(result/'stall_capture.log').write_text(out);assert 'Recorded 240000 frames' in out
assert 'wav_record_ovf=0' in test('stall_status','status')
for side in ('left','right'):s.get(base+'/stall_'+side+'.wav',str(result/('stall_'+side+'.wav')))
# Pause across the finite end of a 1 s capture for longer than FIFO capacity.
# Only ~0.1 s remains to collect; hardware must stop and retain that tail.
remote_end='''import subprocess,os,signal,time,sys
p=subprocess.Popen(sys.argv[1:])
time.sleep(0.9)
if p.poll() is not None:raise RuntimeError('capture exited before pause')
os.kill(p.pid,signal.SIGSTOP)
try:time.sleep(0.4)
finally:os.kill(p.pid,signal.SIGCONT)
sys.exit(p.wait())
'''
(result/'pause_across_end.py').write_text(remote_end);s.put(str(result/'pause_across_end.py'),base+'/pause_across_end.py')
out=run('python3 '+base+'/pause_across_end.py '+tool+' record -n 24000 -B 24 -o '+base+'/finite_end.wav'+flags,True)
(result/'finite_end.log').write_text(out);assert 'Recorded 24000 frames' in out
assert 'wav_record_ovf=0' in test('finite_end_status','status')
for side in ('left','right'):s.get(base+'/finite_end_'+side+'.wav',str(result/('finite_end_'+side+'.wav')))
for trial in (1,2):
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
report={'board':'192.168.1.138','app':app,'tool':tool,'backup':backup,'regs':regs,'dma':dma,'bitstream_sha256':sha,'record_frames':[1,256,513,48000,720000],'stall_test':'10 x 50 ms SIGSTOP during 10 s capture','finite_end_test':'400 ms process pause across the end of 1 s capture','live_record':'2 x 30 s, ANC gain zero, continuous markers and zero faults'}
(result/'validation.json').write_text(json.dumps(report,indent=2)+'\n');print('REC2_HARDWARE_VALIDATION_PASS',json.dumps(report),flush=True)
s.close();c.close()
