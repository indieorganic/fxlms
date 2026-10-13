import paramiko,re,shlex,time,json
from pathlib import Path
repo=Path('/data/github/fxlms');out=repo/'lab/results'/(time.strftime('%Y-%m-%d_%H%M%S')+'_kria138_dma_diagnosis');out.mkdir();Path('/tmp/fxlms_dma_diag_dir').write_text(str(out));(out/'diagnose.py').write_text(Path(__file__).read_text())
pw=re.search(r'`ubuntu`/`([^`]+)`',(repo/'AGENTS.md').read_text()).group(1)
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.1.138',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)
def run(cmd,label):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd),timeout=30);i.write(pw+'\n');i.flush();txt=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();(out/(label+'.txt')).write_text(txt);print(label,txt,flush=True);return rc,txt
try:
 run('hostname; uptime; cat /proc/sys/kernel/random/boot_id; pgrep -x kr260_anc_tool || true','identity')
 run('cat /etc/dfx-mgrd/default_firmware; sha256sum /lib/firmware/xilinx/kr260_axil_dma_drain/kr260_axil_dma_top.bit.bin; ls -l /dev/udmabuf0; cat /sys/class/u-dma-buf/udmabuf0/phys_addr /sys/class/u-dma-buf/udmabuf0/size; dmesg | tail -50','system')
 _,names=run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done','uio');d={l.split(maxsplit=1)[1]:'/dev/'+l.split('/')[4] for l in names.splitlines()}
 tool='/home/ubuntu/kr260_axil_dma/drain_test/kr260_anc_tool';flags=' -r '+d['kr260_axil_regs']+' -u '+d['dma']
 run(tool+' status'+flags,'status_before')
 code="import mmap,os,struct;f=os.open("+repr(d['dma'])+",os.O_RDWR|os.O_SYNC);m=mmap.mmap(f,4096);print({hex(i):hex(struct.unpack_from('<I',m,i)[0]) for i in [0,4,0x18,0x1c,0x28,0x30,0x34,0x48,0x4c,0x58]});m.close();os.close(f)"
 run('python3 -c '+shlex.quote(code),'dma_before')
 rc,_=run(tool+' record -n 513 -B 24 -o /home/ubuntu/kr260_axil_dma/drain_test/diagnostic_513.wav'+flags,'record_513')
 run('python3 -c '+shlex.quote(code),'dma_after');run(tool+' status'+flags,'status_after')
 (out/'result.json').write_text(json.dumps({'record_exit_code':rc,'uio':d},indent=2));print('OUTPUT',out)
finally:c.close()
