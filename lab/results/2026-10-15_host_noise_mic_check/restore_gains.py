"""Restore pre-capture gains after the initial record invocation used default unity."""
import os,re,shlex,json
from pathlib import Path
for k in ('OPENSSL_CONF','OPENSSL_ENGINES','OPENSSL_MODULES'):os.environ.pop(k,None)
import paramiko
P=Path(__file__).resolve().parent;ROOT=P.parents[2];pw=re.search(r'`ubuntu`/`([^`]+)`',(ROOT/'AGENTS.md').read_text())[1]
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.2.226',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=12)
code='import mmap,struct;f=open("/dev/uio5","r+b",buffering=0);m=mmap.mmap(f.fileno(),4096);rd=lambda a:struct.unpack_from("<I",m,a)[0];assert rd(0x40)==0x46584533;assert [rd(a) for a in (8,16,20)]==[0,0,1];struct.pack_into("<I",m,0x98,32768);struct.pack_into("<I",m,0x9c,32768);print([rd(a) for a in (8,16,20,0x98,0x9c)])'
i,o,e=c.exec_command("sudo -S -p '' python3 -c "+shlex.quote(code));i.write(pw+'\n');i.flush();out=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();print(out);assert rc==0;(P/'restored_gains.txt').write_text(out);c.close()
