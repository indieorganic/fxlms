"""Compile the ANC3 tool on aarch64 without loading or modifying an FPGA app."""
import os
for k in ('OPENSSL_CONF','OPENSSL_MODULES','OPENSSL_ENGINES'):os.environ.pop(k,None)
import re,json,hashlib
from pathlib import Path
import paramiko
P=Path(__file__).resolve().parent;R=P.parents[2];src=R/'kr260_dma/sw/kr260_anc3_tool.c'
pw=re.search(r'`ubuntu`/`([^`]+)`',(R/'AGENTS.md').read_text())[1]
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.2.226',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)
base='/home/ubuntu/kr260_anc3_build_tool'
def run(cmd,expected=0):
 _,o,e=c.exec_command(cmd,timeout=60);s=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();assert rc==expected,(rc,s);return s
try:
 arch=run('uname -m').strip();assert arch=='aarch64'
 run('mkdir -p '+base);s=c.open_sftp();s.put(str(src),base+'/kr260_anc3_tool.c');s.close()
 sha=hashlib.sha256(src.read_bytes()).hexdigest();assert sha in run('sha256sum '+base+'/kr260_anc3_tool.c')
 log=run('gcc -O2 -Wall -Wextra -Werror -o '+base+'/kr260_anc3_tool '+base+'/kr260_anc3_tool.c -lm -lpthread')
 for cmd in ('aurras-live','aurras-record'):log+=run(base+'/kr260_anc3_tool '+cmd+' -r /no/uio',2)
 (P/'aarch64_compile.log').write_text(log)
 (P/'aarch64_compile.json').write_text(json.dumps({'architecture':arch,'source_sha256':sha,'tool':base+'/kr260_anc3_tool','compile':'passed with -Werror','removed_commands':'rejected before hardware access','fpga_app_changed':False},indent=2)+'\n')
 print('ANC3_AARCH64_COMPILE_PASS')
finally:c.close()
