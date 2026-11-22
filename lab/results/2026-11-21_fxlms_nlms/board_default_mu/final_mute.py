import os, re, shlex
from pathlib import Path
for k in ("OPENSSL_CONF", "OPENSSL_ENGINES", "OPENSSL_MODULES"): os.environ.pop(k, None)
import paramiko
HERE = Path(__file__).resolve().parent; REPO = HERE.parents[3]
PASS = re.search(r"`ubuntu`/`([^`]+)`", (REPO / "AGENTS.md").read_text()).group(1)
c = paramiko.SSHClient(); c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
c.connect("192.168.2.226", username="ubuntu", password=PASS, look_for_keys=False, allow_agent=False, timeout=15)
names = c.exec_command("grep -l kr260_axil_regs /sys/class/uio/uio*/name")[1].read().decode().split("/")[4]
code = ('import mmap,struct;f=open("/dev/%s","r+b",buffering=0);m=mmap.mmap(f.fileno(),4096);struct.pack_into("<I",m,16,0);'
        'struct.pack_into("<I",m,20,1);print({str(a):struct.unpack_from("<I",m,a)[0] for a in (16,20,0x68,152,156)})') % names
i, o, e = c.exec_command("sudo -S -p '' python3 -c " + shlex.quote(code)); i.write(PASS + "\n"); i.flush()
out = o.read().decode() + e.read().decode(); print(names, out); (HERE / "final_mute.log").write_text(names + " " + out); c.close()
