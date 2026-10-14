"""Compile new tool on the board and verify mode-6 rejection before deployment."""
import os
for key in ('OPENSSL_CONF', 'OPENSSL_ENGINES', 'OPENSSL_MODULES'):
    os.environ.pop(key, None)
import re
import shlex
from pathlib import Path
import paramiko
HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
pw = re.search(r'`ubuntu`/`([^`]+)`', (REPO/'AGENTS.md').read_text())[1]
c = paramiko.SSHClient()
c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
c.connect('192.168.2.226', username='ubuntu', password=pw, look_for_keys=False, allow_agent=False, timeout=10)
base = '/home/ubuntu/kr260_axil_dma/engine_test'
def run(cmd, root=False):
    i,o,e = c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd) if root else cmd, timeout=30)
    if root: i.write(pw+'\n'); i.flush()
    output = o.read().decode()+e.read().decode()
    rc = o.channel.recv_exit_status()
    i.close(); o.close(); e.close()
    return rc,output
try:
    rc,data=run('mkdir -p '+base); assert rc==0
    with c.open_sftp() as s:
        s.put(str(REPO/'kr260_dma/sw/kr260_anc_tool.c'),base+'/kr260_anc_tool.c')
    rc,data=run('gcc -O2 -Wall -Wextra -o '+base+'/kr260_anc_tool '+base+'/kr260_anc_tool.c -lm -lpthread')
    (HERE/'old_image_compile.log').write_text(data); assert rc==0
    rc,data=run(base+'/kr260_anc_tool engine-live -s unused.hex -t 1 -g 0 -r /dev/uio5',True)
    (HERE/'old_image_rejection.log').write_text(data)
    assert rc!=0 and 'requires FXE1' in data, data
    print('ENGINE_OLD_IMAGE_REJECTION_PASS aarch64_compile=PASS')
finally:
    c.close()
