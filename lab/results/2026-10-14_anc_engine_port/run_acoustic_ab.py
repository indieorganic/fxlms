"""Three-core exploratory acoustic captures with one repeatable host stimulus."""
import json
import math
import re
import shlex
import subprocess
import sys
import wave
from pathlib import Path

import os
for key in ("OPENSSL_CONF", "OPENSSL_ENGINES", "OPENSSL_MODULES"):
    os.environ.pop(key, None)
import paramiko

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
HOST = "192.168.2.226"
# Default silent after the first physical run diverged. An explicit value
# reproduces a chosen output level; the original failed run used 2097152.
ENGINE_GAIN = int(os.environ.get("ANC_ENGINE_GAIN_Q23", "0"))
BASE = "/home/ubuntu/kr260_axil_dma/engine_test"
TOOL = BASE + "/kr260_anc_tool"
STIMULUS = REPO / "lab/results/2026-10-13_kria226_noise2_anc_ref_near_host/host_noise2.wav"
PASS = re.search(r"`ubuntu`/`([^`]+)`", (REPO / "AGENTS.md").read_text()).group(1)
client = paramiko.SSHClient()
client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
client.connect(HOST, username="ubuntu", password=PASS, look_for_keys=False,
               allow_agent=False, timeout=15)


def run(command, label, root=False, timeout=90):
    remote = "sudo -S -p '' bash -c " + shlex.quote(command) if root else command
    stdin, stdout, stderr = client.exec_command(remote, timeout=timeout)
    if root:
        stdin.write(PASS + "\n")
        stdin.flush()
    data = stdout.read().decode() + stderr.read().decode()
    code = stdout.channel.recv_exit_status()
    (HERE / (label + ".log")).write_text(data)
    if code:
        raise RuntimeError(f"{label}: exit {code}: {data[-1500:]}")
    return data


def samples(path):
    with wave.open(str(path), "rb") as wav:
        assert wav.getframerate() == 24000 and wav.getnchannels() == 1 and wav.getsampwidth() == 3
        raw = wav.readframes(wav.getnframes())
    return [int.from_bytes(raw[k:k+3], "little", signed=True)
            for k in range(0, len(raw), 3)]


player = None
try:
    assert STIMULUS.exists()
    apps = run("xmutil listapps", "ab_apps", True)
    assert any(line.split() and line.split()[0] == "kr260_axil_dma_engine" and
               line.split()[-1].rstrip(",") == "0" for line in apps.splitlines())
    assert not run("pgrep -af '^(/home/ubuntu/.*/kr260_anc_tool) (identify|live|aurras|engine)' || true",
                   "ab_active").strip()
    uio = run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done', "ab_uio")
    devices = {line.split(maxsplit=1)[1]: "/dev/" + line.split("/")[4]
               for line in uio.splitlines()}
    args = " -r " + devices["kr260_axil_regs"] + " -u " + devices["dma"]
    inputs = " --ref-gain 0.5 --err-gain 0.5"
    status = run(TOOL + " status" + args, "ab_status_before", True)
    assert "version=0x46584531 (ok)" in status
    remote = BASE + "/acoustic_ab"
    run("mkdir -p " + remote + " && chown ubuntu:ubuntu " + remote, "ab_mkdir", True)
    sftp = client.open_sftp()
    sftp.put(str(REPO / "lab/results/2026-10-14_aurras_port/delay12_gain0p1.hex"), remote + "/delay_ir.hex")

    # Identify with host noise off, using the same probe level as the Oct-13 trial.
    if "--resume" not in sys.argv:
        ident = run(TOOL + " identify-record -t 20 -g 2097152 -o " + remote +
                    "/fresh_id" + inputs + args, "ab_identify", True, timeout=70)
        assert "ID_RECORD_PASS" in ident and "record_overflow=0" in ident
        sftp.get(remote + "/fresh_id_shat.hex", str(HERE / "ab_fresh_id_shat.hex"))
        for suffix in ("left.wav", "right.wav", "markers.txt"):
            sftp.get(remote + "/fresh_id_" + suffix, str(HERE / ("fresh_id_" + suffix)))
    assert any(int(line, 16) != 0 for line in (HERE / "ab_fresh_id_shat.hex").read_text().splitlines())

    sink = subprocess.check_output(["pactl", "get-default-sink"], text=True).strip()
    retry = "--polarity-retry" in sys.argv
    if retry:
        report = json.loads((HERE / "acoustic_ab.json").read_text())
        plan = (("aurras_reverse", "aurras-record", "delay_ir.hex", -4194304),)
    else:
        report = {"board": HOST, "app": "kr260_axil_dma_engine", "stimulus": str(STIMULUS),
                  "host_sink": sink, "ref_input_gain": 0.5, "err_input_gain": 0.5,
                  "identification_gain_q23": 2097152, "runs": []}
        plan = (("aurras", "aurras-record", "delay_ir.hex", 4194304),
                ("fxlms", "live-record", "fresh_id_shat.hex", -2097152),
                ("engine", "engine-record", "fresh_id_shat.hex", ENGINE_GAIN))
    for name, command, coeff, gain in plan:
        player = subprocess.Popen(["paplay", "--device=" + sink,
                                   "--volume=65536", str(STIMULUS)])
        try:
            run(TOOL + " record -n 72000 -B 24 -o " + remote + "/" + name +
                "_preflight" + args, name + "_preflight", True)
            peaks = {}
            for side in ("left", "right"):
                local = HERE / (name + "_preflight_" + side + ".wav")
                sftp.get(remote + "/" + name + "_preflight_" + side, str(local))
                v = samples(local)
                peak = max(abs(k) for k in v) / 8388608
                ac = v[24000:48000]
                mean = sum(ac) / len(ac)
                rms = math.sqrt(sum((k-mean)**2 for k in ac)/len(ac))/8388608
                peaks[side] = {"peak_fs": peak, "ac_rms_fs": rms}
                assert 0.0003 < rms and peak < 0.9, (name, side, peaks[side])
            print(name, "PREFLIGHT", json.dumps(peaks), flush=True)
            capture = run(TOOL + " " + command + " -t 14 -s " + remote + "/" +
                          coeff + " -o " + remote + "/" + name + " -g " + str(gain) +
                          inputs + args, name + "_capture", True, timeout=55)
            assert "Captured 480000 stereo frames" in capture
        finally:
            if player.poll() is None:
                player.terminate()
            player.wait(timeout=8)
            player = None
        status = run(TOOL + " status" + args, name + "_status", True)
        assert "live_faults=0x0" in status and "wav_record_ovf=0" in status
        for suffix in ("left.wav", "right.wav", "markers.txt"):
            sftp.get(remote + "/" + name + "_" + suffix,
                     str(HERE / (name + "_" + suffix)))
        marks = dict(line.split("=", 1) for line in
                     (HERE / (name + "_markers.txt")).read_text().splitlines())
        assert int(marks["frames"]) == 480000
        assert 70000 < int(marks["anc_first_frame"]) < 74000
        assert 400000 < int(marks["anc_last_frame"]) < 410000
        report["runs"].append({"name": name, "command": command,
                               "output_gain_q23": gain, "preflight": peaks,
                               "markers": marks, "status": "valid transport"})
        (HERE / "acoustic_ab.json").write_text(json.dumps(report, indent=2) + "\n")
        print(name, "CAPTURE_PASS", flush=True)
    sftp.close()
    print("THREE_CORE_CAPTURE_PASS", flush=True)
finally:
    if player is not None and player.poll() is None:
        player.terminate()
        player.wait(timeout=8)
    client.close()
