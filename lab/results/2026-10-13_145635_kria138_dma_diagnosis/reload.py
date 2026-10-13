import paramiko,re,shlex,time,json
from pathlib import Path
repo=Path('/data/github/fxlms');out=Path(Path('/tmp/fxlms_dma_diag_dir').read_text());(out/'diagnose.py').write_text(Path(__file__).read_text())
pw=re.search(r'`ubuntu`/`([^`]+)`',(repo/'AGENTS.md').read_text()).group(1)
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.1.138',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)
def run(cmd,label):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd),timeout=30);i.write(pw+'\n');i.flush();txt=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();(out/(label+'.txt')).write_text(txt);print(label,txt,flush=True);return rc,txt
try:
 run('for f in /sys/class/uio/uio*/maps/map0/addr; do echo "$f $(cat "$f")"; done; cat /proc/iomem | tail -30; systemctl cat dfx-mgr.service','mapping')
 run('if pgrep -x kr260_anc_tool; then exit 1; fi','idle')
 assert run('xmutil unloadapp','reload_unload')[0]==0
 assert run('xmutil loadapp kr260_axil_dma_drain','reload_load')[0]==0
 _,names=run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done','reload_uio');d={l.split(maxsplit=1)[1]:'/dev/'+l.split('/')[4] for l in names.splitlines()}
 tool='/home/ubuntu/kr260_axil_dma/drain_test/kr260_anc_tool';flags=' -r '+d['kr260_axil_regs']+' -u '+d['dma']
 run(tool+' record -n 513 -B 24 -o /home/ubuntu/kr260_axil_dma/drain_test/diagnostic_reload.wav'+flags,'reload_record')
 run(tool+' status'+flags,'reload_status')
finally:c.close()
