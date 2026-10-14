"""Inject a software mute gap into a zero-output recording; preserve diagnostics."""
import os,json,re,shlex
from pathlib import Path
for k in ('OPENSSL_CONF','OPENSSL_ENGINES','OPENSSL_MODULES'):os.environ.pop(k,None)
import paramiko
HERE=Path(__file__).resolve().parent;REPO=HERE.parents[2]
pw=re.search(r'`ubuntu`/`([^`]+)`',(REPO/'AGENTS.md').read_text())[1]
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.2.226',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)
BASE='/home/ubuntu/kr260_axil_dma/engine3_test'
d=json.loads((HERE/'deployment.json').read_text());regs=d['register_uio'];dma=d['dma_uio']
script='''import subprocess,time,mmap,struct
f=open(REG,'r+b',buffering=0);m=mmap.mmap(f.fileno(),4096)
p=subprocess.Popen(CMD)
try:
 time.sleep(4)
 assert p.poll() is None
 assert struct.unpack_from('<I',m,0x10)[0]==0
 struct.pack_into('<I',m,0x14,1);time.sleep(.25);struct.pack_into('<I',m,0x14,0)
 rc=p.wait(timeout=20)
 assert rc==4,rc
finally:
 struct.pack_into('<I',m,0x10,0);struct.pack_into('<I',m,0x14,1)
 if p.poll() is None:p.terminate();p.wait(timeout=5)
print('INVALID_CAPTURE_PRESERVED')
'''.replace('REG',repr(regs)).replace('CMD',repr([BASE+'/kr260_anc_tool','live-record','-s',BASE+'/test_shat.hex','-o',BASE+'/fragmented','-t','3','-g','0','-r',regs,'-u',dma]))
try:
 s=c.open_sftp()
 with s.open(BASE+'/test_fragment.py','w') as f:f.write(script)
 i,o,e=c.exec_command("sudo -S -p '' python3 "+BASE+'/test_fragment.py',timeout=45);i.write(pw+'\n');i.flush()
 text=o.read().decode()+e.read().decode();code=o.channel.recv_exit_status();(HERE/'capture_preservation.txt').write_text(text);print(text);assert code==0
 for suffix in ('left.wav','right.wav','markers.txt','markers.bin'):s.get(BASE+'/fragmented_'+suffix,str(HERE/('fragmented_'+suffix)))
 m=dict(line.split('=',1) for line in (HERE/'fragmented_markers.txt').read_text().splitlines())
 assert m['capture_valid']=='0' and m['markers_valid']=='0' and m['transport_valid']=='1'
 assert (HERE/'fragmented_markers.bin').stat().st_size==216000
finally:c.close()
