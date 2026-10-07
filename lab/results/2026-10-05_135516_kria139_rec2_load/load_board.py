import paramiko,re,shlex,hashlib,json,time,wave
from pathlib import Path
repo=Path(__file__).resolve().parents[3];out=Path(__file__).resolve().parent
ip='192.168.1.139';app='kr260_axil_dma_rec2';base='/home/ubuntu/kr260_axil_dma/rec2_test';fw='/lib/firmware/xilinx/'+app
bundle=repo/'kr260_dma/fpga/app_axil_dma_rec2';manifest=json.loads((repo/'lab/results/2026-09-30_fifo_fix/build_manifest.json').read_text())
sha=hashlib.sha256((bundle/'kr260_axil_dma_top.bit.bin').read_bytes()).hexdigest();assert sha==manifest['bitstream_sha256']
pw=re.search(r'`ubuntu`/`([^`]+)`',(repo/'AGENTS.md').read_text()).group(1)
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect(ip,username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15);c.get_transport().set_keepalive(15)
def run(cmd,label,root=False):
 print('RUN',cmd,flush=True)
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd) if root else cmd,timeout=60)
 if root:i.write(pw+'\n');i.flush()
 txt=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();(out/(label+'.log')).write_text(txt);print(txt,flush=True)
 if rc:raise RuntimeError((label,rc))
 return txt
try:
 run('test "$(hostname)" = kria139 && hostname && uname -m && uptime','identity')
 apps=run('xmutil listapps','apps_before',True)
 run('if pgrep -x kr260_anc_tool; then exit 1; fi','check_idle')
 run('mkdir -p '+base+'/app','mkdir')
 s=c.open_sftp()
 hashes={}
 for name in ('kr260_axil_dma_top.bit.bin','kr260_axil_dma_top.dtbo','shell.json'):
  hashes[name]=hashlib.sha256((bundle/name).read_bytes()).hexdigest();s.put(str(bundle/name),base+'/app/'+name)
 s.put(str(repo/'kr260_dma/sw/kr260_anc_tool.c'),base+'/kr260_anc_tool.c')
 run('gcc -O2 -Wall -Wextra -o '+base+'/kr260_anc_tool '+base+'/kr260_anc_tool.c -lm -lpthread','compile')
 remote_hashes=run('sha256sum '+base+'/app/kr260_axil_dma_top.bit.bin '+base+'/app/kr260_axil_dma_top.dtbo '+base+'/app/shell.json','staged_hashes')
 for h in hashes.values():assert h in remote_hashes
 active=[line for line in apps.splitlines() if len(line.split())>=6 and line.split()[-1].rstrip(',').isdigit()]
 if active:run('xmutil unloadapp','unload',True)
 run('mkdir -p '+fw+'; cp '+base+'/app/kr260_axil_dma_top.bit.bin '+base+'/app/kr260_axil_dma_top.dtbo '+base+'/app/shell.json '+fw+'/','install',True)
 run('xmutil loadapp '+app,'load',True)
 names=run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done','uio')
 devices={line.split(maxsplit=1)[1]:'/dev/'+line.split('/')[4] for line in names.splitlines()}
 regs=devices['kr260_axil_regs'];dma=devices.get('dma',devices.get('axi_dma_0'));assert dma
 tool=base+'/kr260_anc_tool';flags=' -r '+regs+' -u '+dma+' --ref-gain 0.5 --err-gain 0.5'
 status=run(tool+' status'+flags,'status_loaded',True);assert 'record_caps=0x52454332' in status and 'version=0x46584c31 (ok)' in status
 assert 'SELFTEST_PASS' in run(tool+' selftest'+flags,'selftest',True)
 run(tool+' clock-check'+flags,'clock_check',True)
 run('if [ ! -e /dev/udmabuf0 ]; then insmod /home/ubuntu/udmabuf/u-dma-buf.ko udmabuf0=4194304; fi','dma_buffer',True)
 rec=base+'/bootcheck_20261005.wav'
 assert 'Recorded 513 frames' in run(tool+' record -n 513 -B 24 -o '+rec+flags,'record_check',True)
 for side in ('left','right'):
  name='bootcheck_20261005_'+side+'.wav';s.get(base+'/'+name,str(out/name))
  with wave.open(str(out/name)) as w:assert w.getnframes()==513 and w.getframerate()==24000
 status=run(tool+' status'+flags,'status_final',True)
 assert 'audio_clk_locked=1' in status and 'live_faults=0x0' in status and 'wav_record_ovf=0' in status
 apps=run('xmutil listapps','apps_after',True)
 assert any(line.split()[0]==app and line.split()[-1].rstrip(',')=='0' for line in apps.splitlines() if line.split())
 assert sha in run('sha256sum '+fw+'/kr260_axil_dma_top.bit.bin','installed_hash')
 report={'board':ip,'app':app,'tool':tool,'regs':regs,'dma':dma,'bitstream_sha256':sha,'checks':['on-board tool compile','bundle hashes','selftest','clock-check','513-frame record','active app'],'status':'loaded; checks passed; no acoustic ANC test performed'}
 (out/'deployment.json').write_text(json.dumps(report,indent=2)+'\n');print('DEPLOYMENT_PASS',json.dumps(report),flush=True)
 s.close()
finally:c.close()
