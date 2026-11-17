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
 assert not run('pgrep -x kr260_anc_tool || true').strip()
 run('xmutil unloadapp',True)
 run('xmutil loadapp kr260_axil_dma_drain',True)
 run('xmutil listapps',True)
 names=run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done')
 dev={v.split(maxsplit=1)[1]:'/dev/'+v.split('/')[4] for v in names.splitlines() if v.startswith('/sys/')}
 run('/home/ubuntu/kr260_axil_dma/engine3_test/kr260_anc_tool record -n 513 -B 24 -o /home/ubuntu/kr260_axil_dma/setup_20261117/improvement_restore_check -r '+dev['kr260_axil_regs']+' -u '+dev['dma'],True)
 run('/home/ubuntu/kr260_axil_dma/engine3_test/kr260_anc_tool status -r '+dev['kr260_axil_regs'],True)
finally:c.close()
