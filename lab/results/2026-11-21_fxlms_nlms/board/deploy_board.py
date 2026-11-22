"""Deploy the separate ANC3 NLMS app (kr260_anc3_nlms) and smoke-test it.

Adapted from ../../2026-11-17_anc3_board/deploy_board.py. Existing apps and
bundles (including kr260_anc3) are retained; this switches the loaded app."""
import hashlib
import json
import re
import shlex
from pathlib import Path

import os
# PetaLinux SDK exports incompatible host OpenSSL paths. Use system defaults.
for key in ("OPENSSL_CONF", "OPENSSL_ENGINES", "OPENSSL_MODULES"):
    os.environ.pop(key, None)
import paramiko

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
APP = "kr260_anc3_nlms"
HOST = "192.168.2.226"
BASE = "/home/ubuntu/kr260_anc3_nlms/test"
BUNDLE = REPO / "kr260_dma/fpga/app_anc3_nlms"
PASS = re.search(r"`ubuntu`/`([^`]+)`", (REPO / "AGENTS.md").read_text()).group(1)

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
        raise RuntimeError(f"{label}: exit {code}: {data[-1000:]}")
    return data


try:
    assert "aarch64" in run("uname -m && hostname", "identity")
    before = run("xmutil listapps", "apps_before", True)
    run("if pgrep -x kr260_anc_tool; then exit 1; fi", "check_idle")
    run("mkdir -p " + BASE + "/app", "mkdir")
    sftp = client.open_sftp()
    files = ("kr260_axil_dma_top.bit.bin", "kr260_axil_dma_top.dtbo", "shell.json")
    local_hashes = {}
    for name in files:
        local_hashes[name] = hashlib.sha256((BUNDLE / name).read_bytes()).hexdigest()
        sftp.put(str(BUNDLE / name), BASE + "/app/" + name)
    sftp.put(str(REPO / "kr260_dma/sw/kr260_anc3_tool.c"), BASE + "/kr260_anc_tool.c")
    staged = run("sha256sum " + " ".join(BASE + "/app/" + n for n in files), "staged_hashes")
    assert all(h in staged for h in local_hashes.values())
    run("gcc -O2 -Wall -Wextra -Werror -o " + BASE + "/kr260_anc_tool " +
        BASE + "/kr260_anc_tool.c -lm -lpthread", "compile")
    if any(line.split() and line.split()[-1].rstrip(",") == "0"
           for line in before.splitlines()):
        run("xmutil unloadapp", "unload", True)
    fw = "/lib/firmware/xilinx/" + APP
    run("mkdir -p " + fw + "; cp " + BASE + "/app/* " + fw + "/", "install", True)
    loaded = run("xmutil loadapp " + APP, "load", True)
    if "load Error" in loaded or "loaded to slot" not in loaded:
        run("xmutil listapps; journalctl -u dfx-mgr --no-pager -n 35; dmesg | tail -45", "load_diagnostics", True)
        raise RuntimeError("xmutil did not load the ANC3 NLMS app: " + loaded)
    names = run("for f in /sys/class/uio/uio*/name; do echo \"$f $(cat \"$f\")\"; done", "uio")
    devices = {line.split(maxsplit=1)[1]: "/dev/" + line.split("/")[4]
               for line in names.splitlines()}
    regs = devices["kr260_axil_regs"]
    dma = devices.get("dma", devices.get("axi_dma_0"))
    assert dma
    tool = BASE + "/kr260_anc_tool"
    args = " -r " + regs + " -u " + dma
    status = run(tool + " status" + args, "status", True)
    assert "version=0x414e4333 (ok)" in status and "record_caps=0x52454332" in status
    assert "SELFTEST_PASS" in run(tool + " selftest" + args, "selftest", True)
    run(tool + " clock-check" + args, "clock_check", True)
    run("if [ ! -e /dev/udmabuf0 ]; then insmod /home/ubuntu/udmabuf/u-dma-buf.ko udmabuf0=4194304; fi",
        "dma_buffer", True)
    assert "Recorded 513 frames" in run(tool + " record -n 513 -B 24 -o " +
                                         BASE + "/bootcheck.wav" + args, "record_check", True)
    end = run(tool + " status" + args, "status_final", True)
    assert "live_faults=0x0" in end and "wav_record_ovf=0" in end
    installed = run("sha256sum " + fw + "/kr260_axil_dma_top.bit.bin", "installed_hash", True)
    assert local_hashes[files[0]] in installed
    result = {"board": HOST, "app": APP, "tool": tool, "register_uio": regs,
              "dma_uio": dma, "bitstream_sha256": local_hashes[files[0]],
              "checks": ["ANC3 version", "aarch64 compile", "selftest", "clock-check",
                         "513-frame DDR record", "zero faults and record overflow",
                         "installed bitstream hash"]}
    (HERE / "deployment.json").write_text(json.dumps(result, indent=2) + "\n")
    print("ANC3_NLMS_DEPLOY_PASS", json.dumps(result), flush=True)
    sftp.close()
finally:
    client.close()
