"""Silent mode-6 live/DDR smoke test on the separately loaded FXE2 app."""
import json
import sys
import re
import shlex
from pathlib import Path

import os
# PetaLinux SDK exports incompatible host OpenSSL paths. Use system defaults.
for key in ("OPENSSL_CONF", "OPENSSL_ENGINES", "OPENSSL_MODULES"):
    os.environ.pop(key, None)
import paramiko

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
PASS = re.search(r"`ubuntu`/`([^`]+)`", (REPO / "AGENTS.md").read_text()).group(1)
HOST = "192.168.2.226"
BASE = "/home/ubuntu/kr260_axil_dma/engine2_test"
TOOL = BASE + "/kr260_anc_tool"

client = paramiko.SSHClient()
client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
client.connect(HOST, username="ubuntu", password=PASS, look_for_keys=False,
               allow_agent=False, timeout=15)


def run(command, label, root=False):
    remote = "sudo -S -p '' bash -c " + shlex.quote(command) if root else command
    stdin, stdout, stderr = client.exec_command(remote, timeout=60)
    if root:
        stdin.write(PASS + "\n")
        stdin.flush()
    data = stdout.read().decode() + stderr.read().decode()
    code = stdout.channel.recv_exit_status()
    (HERE / (label + ".log")).write_text(data)
    if code:
        raise RuntimeError(f"{label}: exit {code}: {data[-1200:]}")
    return data


try:
    deploy=json.loads((HERE/'deployment.json').read_text())
    args=' -r '+deploy['register_uio']+' -u '+deploy['dma_uio']
    if '--status-only' not in sys.argv:
        data=run(TOOL+' engine-live -t 1 -g 0 -s '+BASE+'/test_shat.hex'+args+
                 ' --engine-id-gain 0.03125 --engine-id-err-gain 0.5 --engine-mu 12345',
                 'runtime_mu',True)
        assert 'engine_mu_q15=12345' in data and 'engine_guard_trip=0' in data
        assert 'engine_requested_mu_q15=12345' in data
        print('ENGINE_RUNTIME_MU_PASS')
    status=run(TOOL+' status'+args,'final_status',True)
    assert 'live_faults=0x0' in status and 'wav_record_ovf=0' in status
    print(status)
finally:
    client.close()
