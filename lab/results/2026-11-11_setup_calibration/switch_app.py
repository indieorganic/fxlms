"""Switch between retained objective images only while host/board playback is idle."""
import os
for k in ('OPENSSL_CONF','OPENSSL_ENGINES','OPENSSL_MODULES'):os.environ.pop(k,None)
import sys,json,re,shlex,hashlib,subprocess
from pathlib import Path
import paramiko
P=Path(__file__).resolve().parent;ROOT=P.parents[2];objective=int(sys.argv[1]);assert objective in (0,1)
app='kr260_axil_dma_engine3'+('_obj1' if objective else '')
bundle=ROOT/'kr260_dma/fpga'/('app_axil_dma_engine3'+('_obj1' if objective else ''))
expected=hashlib.sha256((bundle/'kr260_axil_dma_top.bit.bin').read_bytes()).hexdigest()
pw=re.search(r'`ubuntu`/`([^`]+)`',(ROOT/'AGENTS.md').read_text())[1]
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.2.226',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)
log=[]
def run(cmd):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd),timeout=60);i.write(pw+'\n');i.flush();out=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();log.append(out);assert rc==0,out;return out
try:
 assert subprocess.run(['pgrep','-x','paplay'],capture_output=True).returncode==1
 assert not run('pgrep -x kr260_anc_tool || true').strip()
 assert expected in run('sha256sum /lib/firmware/xilinx/'+app+'/kr260_axil_dma_top.bit.bin')
 run('if [ ! -e /dev/udmabuf0 ]; then insmod /home/ubuntu/udmabuf/u-dma-buf.ko udmabuf0=4194304; fi')
 run('xmutil unloadapp');out=run('xmutil loadapp '+app);assert 'loaded to slot' in out and 'load Error' not in out
 apps=run('xmutil listapps');assert any(l.split() and l.split()[0]==app and l.split()[-1].rstrip(',')=='0' for l in apps.splitlines())
 names=run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done');dev={v.split(maxsplit=1)[1]:'/dev/'+v.split('/')[4] for v in names.splitlines()}
 tool='/home/ubuntu/kr260_axil_dma/'+('engine3_obj1_test' if objective else 'engine3_test')+'/kr260_anc_tool'
 flags=' -r '+dev['kr260_axil_regs']+' -u '+dev['dma']+' --ref-gain 0.5 --err-gain 0.5'
 assert 'SELFTEST_PASS' in run(tool+' selftest'+flags)
 run(tool+' clock-check'+flags)
 out=run(tool+' record -n 513 -B 24 -o /home/ubuntu/kr260_axil_dma/objective_switch_check'+flags);assert 'Recorded 513 frames' in out
 status=run(tool+' status'+flags);assert 'version=0x46584533 (ok)' in status and 'live_faults=0x0' in status
 print(app,expected,'PASS')
finally:
 (P/f'switch_objective{objective}.log').write_text('\n'.join(log));c.close()
