import subprocess,runpy,paramiko,re,shlex,time,json
from pathlib import Path
repo=Path('/data/github/fxlms')
out=repo/'lab/results'/(time.strftime('%Y-%m-%d_%H%M%S')+'_kria138_path_identification_50pct');out.mkdir()
source=Path('/tmp/fxlms_idrecord_139_440_50.py').read_text()
source=source.replace("out=repo/'lab/results'/(time.strftime('%Y-%m-%d_%H%M%S')+'_kria139_440hz_anc_50pct_preparation');out.mkdir()",'out=Path('+repr(str(out))+')')
source=source.replace('192.168.1.139','192.168.1.138')
(out/'run_probe.py').write_text(source)
pw=re.search(r'`ubuntu`/`([^`]+)`',(repo/'AGENTS.md').read_text()).group(1)
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.1.138',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)
def run(cmd):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd),timeout=60);i.write(pw+'\n');i.flush();s=o.read().decode()+e.read().decode();print(s,flush=True)
 with (out/'load.log').open('a') as f:f.write(cmd+'\n'+s+'\n')
 assert o.channel.recv_exit_status()==0
 return s
try:
 assert run('hostname').strip()=='kria'
 run('if pgrep -x kr260_anc_tool; then exit 1; fi')
 assert 'd8a4d7ed9f76cecffa1e1303a97af0e1acda950513ea54d779d5a1d175f2ca03' in run('sha256sum /lib/firmware/xilinx/kr260_axil_dma_drain/kr260_axil_dma_top.bit.bin')
 apps=run('xmutil listapps')
 if not any(l.split()[0]=='kr260_axil_dma_drain' and l.split()[-1].rstrip(',')=='0' for l in apps.splitlines() if l.split()):
  if any(l.split()[-1].rstrip(',')=='0' for l in apps.splitlines() if l.split()):run('xmutil unloadapp')
  run('xmutil loadapp kr260_axil_dma_drain')
 run('if [ ! -e /dev/udmabuf0 ]; then insmod /home/ubuntu/udmabuf/u-dma-buf.ko udmabuf0=4194304; fi')
finally:c.close()
mute=subprocess.check_output(['pactl','get-sink-mute','@DEFAULT_SINK@'],text=True).strip()
print('OUTPUT',out,flush=True)
try:
 subprocess.run(['pactl','set-sink-mute','@DEFAULT_SINK@','1'],check=True)
 runpy.run_path(str(out/'run_probe.py'),run_name='__main__')
finally:subprocess.run(['pactl','set-sink-mute','@DEFAULT_SINK@','1' if mute.endswith('yes') else '0'],check=True)
