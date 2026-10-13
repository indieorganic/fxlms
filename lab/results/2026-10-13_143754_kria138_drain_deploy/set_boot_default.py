import paramiko,re,shlex,time,json
from pathlib import Path
repo=Path('/data/github/fxlms');out=repo/'lab/results/2026-10-13_143754_kria138_drain_deploy'
pw=re.search(r'`ubuntu`/`([^`]+)`',(repo/'AGENTS.md').read_text()).group(1)
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.1.138',username='ubuntu',password=pw,allow_agent=False,look_for_keys=False,timeout=15)
def run(cmd,name):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd),timeout=40);i.write(pw+'\n');i.flush();txt=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();(out/(name+'.log')).write_text(txt);print(txt,flush=True)
 if rc:raise RuntimeError((name,rc))
 return txt
try:
 run('hostname; systemctl cat dfx-mgr.service; cat /etc/dfx-mgrd/default_firmware; cat /usr/bin/xlnx-firmware-detect','boot_inspection')
 run("test \"$(hostname)\" = kria; if pgrep -x kr260_anc_tool; then exit 1; fi",'boot_idle')
 run("set -e; if [ -f /etc/dfx-mgrd/default_firmware ]; then cp -an /etc/dfx-mgrd/default_firmware /etc/dfx-mgrd/default_firmware.before-drain-20261013; fi; printf 'kr260_axil_dma_drain\\n' > /etc/dfx-mgrd/default_firmware; systemctl enable dfx-mgr.service; /usr/bin/xlnx-firmware-detect; cat /etc/dfx-mgrd/default_firmware",'boot_default')
 run('xmutil unloadapp','boot_unload')
 run('systemctl restart dfx-mgr.service','boot_restart')
 for n in range(20):
  time.sleep(1)
  txt=run('xmutil listapps','boot_apps')
  if any(line.split()[0]=='kr260_axil_dma_drain' and line.split()[-1].rstrip(',')=='0' for line in txt.splitlines() if line.split()):break
 else:raise RuntimeError('drain image did not autoload after manager restart')
 names=run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done','boot_uio');devices={line.split(maxsplit=1)[1]:'/dev/'+line.split('/')[4] for line in names.splitlines()}
 tool='/home/ubuntu/kr260_axil_dma/drain_test/kr260_anc_tool';flags=' -r '+devices['kr260_axil_regs']+' -u '+devices.get('dma',devices.get('axi_dma_0'))
 assert 'SELFTEST_PASS' in run(tool+' selftest'+flags,'boot_selftest')
 assert 'record_caps=0x52454332' in run(tool+' status'+flags,'boot_status')
 run('systemctl is-enabled dfx-mgr.service; systemctl is-active dfx-mgr.service; journalctl -u dfx-mgr.service -n 20 --no-pager','boot_service')
 (out/'boot_default.json').write_text(json.dumps(dict(board='192.168.1.138',hostname='kria',default_firmware='kr260_axil_dma_drain',config='/etc/dfx-mgrd/default_firmware',verification='Manager restarted, drain image automatically loaded, selftest passed; no full reboot performed'),indent=2));print('BOOT_DEFAULT_VERIFIED',flush=True)
finally:c.close()
