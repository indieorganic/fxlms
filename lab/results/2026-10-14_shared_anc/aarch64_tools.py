import os,re,shlex
from pathlib import Path
for k in ('OPENSSL_CONF','OPENSSL_ENGINES','OPENSSL_MODULES'):os.environ.pop(k,None)
import paramiko
p=Path(__file__).resolve().parent;root=p.parents[2]
pw=re.search(r'`ubuntu`/`([^`]+)`',(root/'AGENTS.md').read_text())[1]
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.2.226',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)
try:
 _,o,e=c.exec_command('mkdir -p /home/ubuntu/kr260_axil_dma/engine3_test/tests');assert o.channel.recv_exit_status()==0
 s=c.open_sftp()
 for name in ('kr260_anc_tool.c','kr260_axil_tool.c','tests/test_shared_config.c','tests/test_engine_config.c'):
  s.put(str(root/'kr260_dma/sw'/name),'/home/ubuntu/kr260_axil_dma/engine3_test/'+name)
 cmd='cd /home/ubuntu/kr260_axil_dma/engine3_test && uname -m && gcc -O2 -Wall -Wextra kr260_anc_tool.c -lm -lpthread -o kr260_anc_tool && gcc -O2 -Wall -Wextra tests/test_shared_config.c -lm -lpthread -o test_shared && ./test_shared && gcc -O2 -Wall -Wextra tests/test_engine_config.c -lm -lpthread -o test_engine && ./test_engine && gcc -O2 -Wall -Wextra kr260_axil_tool.c -lm -o kr260_axil_tool && ./kr260_axil_tool live -g 8388608; test $? -eq 2'
 _,o,e=c.exec_command(cmd,timeout=60);txt=o.read().decode()+e.read().decode();code=o.channel.recv_exit_status();(p/'aarch64_config.txt').write_text(txt);print(txt);assert code==0
finally:c.close()
