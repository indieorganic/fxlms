import paramiko,re,shlex,time,json
from pathlib import Path
repo=Path('/data/github/fxlms');out=repo/'lab/results'/(time.strftime('%Y-%m-%d_%H%M%S')+'_kria139_reboot_test');out.mkdir();(out/'reboot_test.py').write_text(Path(__file__).read_text());print('OUTPUT',out,flush=True)
pw=re.search(r'`ubuntu`/`([^`]+)`',(repo/'AGENTS.md').read_text()).group(1)
def connect():
 c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.1.139',username='ubuntu',password=pw,allow_agent=False,look_for_keys=False,timeout=6,auth_timeout=6,banner_timeout=6);return c
def run(c,cmd,name,root=False):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd) if root else cmd,timeout=30)
 if root:i.write(pw+'\n');i.flush()
 txt=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();(out/(name+'.log')).write_text(txt);print(name,txt,flush=True)
 if rc:raise RuntimeError((name,rc))
 return txt
c=connect();oldkey=c.get_transport().get_remote_server_key().asbytes();oldboot=run(c,'cat /proc/sys/kernel/random/boot_id','boot_before').strip()
run(c,"test \"$(hostname)\" = kria139; if pgrep -x kr260_anc_tool; then exit 1; fi",'idle_check')
run(c,'systemd-run --unit=fxlms-reboot-test --on-active=3 /usr/sbin/reboot','schedule_reboot',True);c.close();start=time.monotonic();print('REBOOT_SCHEDULED',flush=True)
for attempt in range(60):
 time.sleep(5)
 try:
  c=connect()
  if c.get_transport().get_remote_server_key().asbytes()!=oldkey:raise RuntimeError('SSH host key changed')
  newboot=run(c,'cat /proc/sys/kernel/random/boot_id','boot_after').strip()
  if newboot==oldboot:c.close();continue
  print('REBOOT_CONFIRMED',flush=True);break
 except (paramiko.SSHException,OSError,EOFError) as exc:
  print('Waiting for board: '+type(exc).__name__,flush=True)
else:raise RuntimeError('Board did not return with a new boot ID within timeout')
try:
 identity=run(c,'hostname; uptime; ip -br -4 address; ip -4 route','network_after')
 assert 'kria139' in identity and '192.168.1.139/24' in identity and '10.42.0.3/24' in identity
 for n in range(15):
  apps=run(c,'xmutil listapps','apps_after',True)
  if any(line.split()[0]=='kr260_axil_dma_rec2' and line.split()[-1].rstrip(',')=='0' for line in apps.splitlines() if line.split()):break
  time.sleep(2)
 else:raise RuntimeError('REC2 did not automatically load after reboot')
 names=run(c,'for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done','uio_after');devices={line.split(maxsplit=1)[1]:'/dev/'+line.split('/')[4] for line in names.splitlines()}
 tool='/home/ubuntu/kr260_axil_dma/rec2_test/kr260_anc_tool';flags=' -r '+devices['kr260_axil_regs']+' -u '+devices.get('dma',devices.get('axi_dma_0'))
 assert 'SELFTEST_PASS' in run(c,tool+' selftest'+flags,'selftest',True)
 run(c,tool+' clock-check'+flags,'clock_check',True)
 status=run(c,tool+' status'+flags,'status',True)
 assert 'record_caps=0x52454332' in status and 'audio_clk_locked=1' in status and 'live_faults=0x0' in status
 run(c,'systemctl is-enabled dfx-mgr.service; systemctl is-active dfx-mgr.service; cat /etc/dfx-mgrd/default_firmware; sha256sum /lib/firmware/xilinx/kr260_axil_dma_rec2/kr260_axil_dma_top.bit.bin','boot_config',True)
 report=dict(board='192.168.1.139',hostname='kria139',boot_id_before=oldboot,boot_id_after=newboot,elapsed_seconds=round(time.monotonic()-start,1),autoload='kr260_axil_dma_rec2',wifi='192.168.1.139/24',eth1='10.42.0.3/24',checks=['new boot ID','persistent hostname and network addresses','automatic REC2 load','selftest','clock lock','zero live faults'])
 (out/'reboot_validation.json').write_text(json.dumps(report,indent=2));print('REBOOT_TEST_PASS',flush=True)
finally:c.close()
