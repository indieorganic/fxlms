import paramiko,re,time,json
from pathlib import Path
repo=Path('/data/github/fxlms');out=repo/'lab/results'/ (time.strftime('%Y-%m-%d_%H%M%S')+'_reboot_anc_retry');out.mkdir();Path('/tmp/fxlms_reboot_result_dir').write_text(str(out))
pw=re.search(r'`ubuntu`/`([^`]+)`',(repo/'AGENTS.md').read_text()).group(1)
def connect():
 c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.1.138',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=5,banner_timeout=5,auth_timeout=5);return c
c=connect();i,o,e=c.exec_command('cat /proc/sys/kernel/random/boot_id; uptime',timeout=10);before=o.read().decode();(out/'before.txt').write_text(before);old=before.splitlines()[0];print('BEFORE',before,flush=True)
i,o,e=c.exec_command("sudo -S -p '' reboot",timeout=10);i.write(pw+'\n');i.flush();time.sleep(2);c.close();print('REBOOT_REQUESTED',out,flush=True)
end=time.monotonic()+180
while time.monotonic()<end:
 time.sleep(5)
 try:
  c=connect();i,o,e=c.exec_command('cat /proc/sys/kernel/random/boot_id; uptime',timeout=10);after=o.read().decode();c.close()
  if after.splitlines()[0]!=old:
   (out/'after.txt').write_text(after);(out/'reboot.json').write_text(json.dumps({'board':'192.168.1.138','old_boot_id':old,'new_boot_id':after.splitlines()[0],'reboot_verified':True},indent=2)+'\n');print('REBOOT_VERIFIED',after,flush=True);break
 except Exception as exc:print('WAITING',type(exc).__name__,flush=True)
else:raise RuntimeError('Board did not return with new boot ID within 180 seconds')
