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
test('loopback','loopback -t 2 -g 83886','live_faults=0x0')
test('play','play -i '+base+'/tone_quiet.wav')
test('wav_loopback','wav-loopback -i '+base+'/tone_quiet.wav -o '+base+'/wavloop.wav')
assert 'wav_record_ovf=0' in test('final_status','status')
for side in ('left','right'):s.get(base+'/wavloop_'+side+'.wav',str(result/('wavloop_'+side+'.wav')))
apps=run('xmutil listapps',True);(result/'loaded_apps.log').write_text(apps)
assert sha in run('sha256sum /lib/firmware/xilinx/kr260_axil_dma_rec2/kr260_axil_dma_top.bit.bin')
report={'board':'192.168.1.138','app':app,'tool':tool,'regs':regs,'dma':dma,'bitstream_sha256':sha,'record_frames':[1,256,513,48000,720000],'stall_test':'10 x 50 ms SIGSTOP during 10 s capture: PASS','finite_end_test':'400 ms process pause across end of 1 s capture: PASS','phase4':'PASS; 0/48000 Y and E mismatches; 14.17 dB digital attenuation','live_record':'Two 30 s attempts failed with live_faults=0x4; record overflow stayed zero','normal_app_promoted':False,'status':'REC2 image loaded; FIFO transport tests pass; live ANC validation fails'}
(result/'validation.json').write_text(json.dumps(report,indent=2)+'\n')
print('REC2_DEPLOYED_WITH_ANC_VALIDATION_FAILURE',json.dumps(report),flush=True)
s.close();c.close()
