"""Silent mode-6 live/DDR smoke test on the separately loaded FXE2 app."""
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
    apps = run("xmutil listapps", "validation_apps", True)
    assert any(line.split() and line.split()[0] == "kr260_axil_dma_engine2" and
               line.split()[-1].rstrip(",") == "0" for line in apps.splitlines())
    sftp = client.open_sftp()
    sftp.put(str(REPO / "kr260_dma/sw/kr260_anc_tool.c"), BASE + "/kr260_anc_tool.c")
    run("gcc -O2 -Wall -Wextra -o " + TOOL + " " + BASE +
        "/kr260_anc_tool.c -lm -lpthread", "validation_compile")
    sftp.put(str(REPO / "matlab/matlab_out_bittrue_fixed_v2_24k/shat_final_q23_hex.txt"), BASE + "/test_shat.hex")
    deploy = json.loads((HERE / "deployment.json").read_text())
    args = " -r " + deploy["register_uio"] + " -u " + deploy["dma_uio"] + " --ref-gain 0.5 --err-gain 0.5 --engine-id-gain 0.03125 --engine-id-err-gain 0.5"
    vectors = BASE + "/phase4_data/"
    run("mkdir -p " + vectors, "vectors_mkdir")
    items = (("-k", "shat_final_q23_hex"), ("-p", "s_true_q23_int"),
             ("-x", "x_q23_int"), ("-d", "d_q23_int"),
             ("-y", "y_q23_int"), ("-e", "e_q23_int"))
    for _, name in items:
        sftp.put(str(REPO / "matlab/matlab_out_bittrue_fixed_v2_24k" / (name + ".txt")),
                 vectors + name + ".txt")
    phase_args = " ".join(flag + " " + vectors + name + ".txt" for flag, name in items)
    phase = run(TOOL + " phase4 " + phase_args + args, "phase4", True)
    assert "PHASE4_CLOSED_LOOP: PASS" in phase
    output = run(TOOL + " engine-record -s " + BASE + "/test_shat.hex" +
                 " -o " + BASE + "/engine_silent -t 1 -g 0" + args,
                 "engine_silent_record", True)
    assert "Captured 168000 stereo frames" in output
    sftp.get(BASE + "/engine_silent_markers.txt", str(HERE / "engine_silent_markers.txt"))
    marker = (HERE / "engine_silent_markers.txt").read_text()
    assert "algorithm=anc_engine" in marker
    fields = dict(line.split("=", 1) for line in marker.splitlines())
    assert 23000 < int(fields["engine_samples"]) < 25000
    assert int(fields["engine_guard_trip"])==0 and int(fields["engine_weight_q"])==24
    first = int(re.search(r"anc_first_frame=(\d+)", marker).group(1))
    last = int(re.search(r"anc_last_frame=(\d+)", marker).group(1))
    assert 70000 < first < 74000 and 94000 < last < 98000
    legacy = run(TOOL + " live-record -s " + vectors +
                 "shat_final_q23_hex.txt -o " + BASE + "/fxlms_silent -t 1 -g 0" + args,
                 "fxlms_silent_record", True)
    assert "Captured 168000 stereo frames" in legacy
    sftp.get(BASE + "/fxlms_silent_markers.txt", str(HERE / "fxlms_silent_markers.txt"))
    legacy_markers = dict(line.split("=", 1) for line in
                          (HERE / "fxlms_silent_markers.txt").read_text().splitlines())
    assert "algorithm" not in legacy_markers
    assert all(v.isdigit() for v in legacy_markers.values())
    # Retain the existing second core and exercise the full 30-second contract.
    sftp.put(str(REPO / "lab/results/2026-10-14_aurras_port/delay12_gain0p1.hex"), BASE + "/delay_ir.hex")
    aurras = run(TOOL + " aurras-record -s " + BASE + "/delay_ir.hex -o " +
                 BASE + "/aurras_silent -t 1 -g 0" + args, "aurras_silent_record", True)
    assert "Captured 168000 stereo frames" in aurras
    long_run = run(TOOL + " engine-record -s " + BASE + "/test_shat.hex -o " +
                   BASE + "/engine_30s -t 24 -g 0" + args, "engine_30s_record", True)
    assert "Captured 720000 stereo frames" in long_run
    sftp.get(BASE + "/engine_30s_markers.txt", str(HERE / "engine_30s_markers.txt"))
    long_fields = dict(line.split("=", 1) for line in (HERE / "engine_30s_markers.txt").read_text().splitlines())
    assert 575000 < int(long_fields["engine_samples"]) < 577000
    live = run(TOOL + " engine-live -s " + BASE + "/test_shat.hex -t 1 -g 0" + args,
               "engine_live", True)
    assert "engine_samples=" in live
    status = run(TOOL + " status" + args, "validation_status", True)
    assert "live_faults=0x0" in status and "wav_record_ovf=0" in status
    result = {"board": HOST, "app": "kr260_axil_dma_engine2", "frames": 168000,
              "anc_first_frame": first, "anc_last_frame": last,
              "output_gain_q23": 0, "live_faults": 0, "record_overflow": 0,
              "phase4": "bit-exact PASS", "fxlms_marker_compatibility": "PASS",
              "aurras_capture": "PASS", "engine_30s_frames": 720000,
              "engine_30s_samples": int(long_fields["engine_samples"]),
              "engine_live": "PASS",
              "status": "silent mode-6 transport check passed; no acoustic attenuation measured"}
    (HERE / "silent_validation.json").write_text(json.dumps(result, indent=2) + "\n")
    print("ENGINE_SILENT_PASS", json.dumps(result), flush=True)
    sftp.close()
finally:
    client.close()
