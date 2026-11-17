import os,re,shlex
from pathlib import Path
for k in ('OPENSSL_CONF','OPENSSL_ENGINES','OPENSSL_MODULES'):os.environ.pop(k,None)
import paramiko
pw=re.search(r'`ubuntu`/`([^`]+)`',Path('/data/fxlms/AGENTS.md').read_text())[1]
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.2.226',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=12)
def run(cmd,root=False):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd) if root else cmd,timeout=20)
 if root:i.write(pw+'\n');i.flush()
 out=o.read().decode()+e.read().decode();print(out);print('exit',o.channel.recv_exit_status());return out
try:
 apps=run('xmutil listapps',True)
 assert any(v.split() and v.split()[0]=='kr260_axil_dma_drain' and v.split()[-1].rstrip(',')=='0' for v in apps.splitlines())
 names=run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done')
 dev={v.split(maxsplit=1)[1]:'/dev/'+v.split('/')[4] for v in names.splitlines() if v.startswith('/sys/')}
 code='import mmap,struct,json;f=open('+repr(dev['kr260_axil_regs'])+',"r+b",buffering=0);m=mmap.mmap(f.fileno(),4096);assert struct.unpack_from("<I",m,8)[0]==0;struct.pack_into("<I",m,16,0);struct.pack_into("<I",m,20,1);struct.pack_into("<I",m,152,65536);struct.pack_into("<I",m,156,32768);print(json.dumps({str(a):struct.unpack_from("<I",m,a)[0] for a in (8,16,20,152,156)}))'
 controls=run('python3 -c '+shlex.quote(code),True)
 Path(__file__).with_name('restored_controls.json').write_text(controls)
 run('/home/ubuntu/kr260_axil_dma/engine3_test/kr260_anc_tool status -r '+dev['kr260_axil_regs'],True)
finally:c.close()
