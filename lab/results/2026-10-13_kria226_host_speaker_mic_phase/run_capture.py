"""Play a host 440 Hz tone and capture both synchronized KR260 ADC channels."""
import json
import math
import re
import shlex
import struct
import subprocess
import time
import wave
from pathlib import Path

import paramiko

ROOT = Path("/data/fxlms")
OUT = Path(__file__).resolve().parent
HOST = "192.168.2.226"
TOOL = "/home/ubuntu/kr260_axil_dma/drain_test/kr260_anc_tool"
PASSWORD = re.search(r"`ubuntu`/`([^`]+)`", (ROOT / "AGENTS.md").read_text()).group(1)

client = paramiko.SSHClient()
client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
client.connect(HOST, username="ubuntu", password=PASSWORD,
               look_for_keys=False, allow_agent=False, timeout=10)


def start(cmd, root=False, timeout=30):
    full = "sudo -S -p '' bash -c " + shlex.quote(cmd) if root else cmd
    stdin, stdout, stderr = client.exec_command(full, timeout=timeout)
    if root:
        stdin.write(PASSWORD + "\n")
        stdin.flush()
    return stdout, stderr


def finish(pair, name):
    stdout, stderr = pair
    output = stdout.read().decode() + stderr.read().decode()
    rc = stdout.channel.recv_exit_status()
    (OUT / (name + ".log")).write_text(output)
    print(name, "rc", rc, output.strip()[:400], flush=True)
    if rc:
        raise RuntimeError((name, rc))
    return output


def run(cmd, name, root=False):
    return finish(start(cmd, root), name)


player = None
try:
    names = run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done', "uio")
    devices = {line.split(maxsplit=1)[1]: "/dev/" + line.split("/")[4]
               for line in names.splitlines()}
    flags = (" -r " + devices["kr260_axil_regs"] + " -u " + devices["dma"]
             + " --ref-gain 0.5 --err-gain 0.5")
    active = run("pgrep -af '^(/home/ubuntu/.*/(kr260_anc_tool|tool)) "
                 "(identify|identify-record|live|live-record|play|wav-loopback)' || true",
                 "active_processes")
    assert not active.strip(), "Another board audio operation is active"
    status = run(TOOL + " status" + flags, "status_before", True)
    assert "audio_clk_locked=1" in status and "record_caps=0x52454332" in status
    assert "u_dma_buf" in run("lsmod | grep u_dma_buf", "udmabuf")

    sink = subprocess.check_output(["pactl", "get-default-sink"], text=True).strip()
    (OUT / "host_sink.txt").write_text(
        subprocess.check_output(["pactl", "list", "sinks"], text=True))
    fs_host = 48000
    duration_host = 10
    amplitude = 0.06
    stimulus = OUT / "host_440hz.wav"
    with wave.open(str(stimulus), "wb") as wav:
        wav.setnchannels(2)
        wav.setsampwidth(2)
        wav.setframerate(fs_host)
        frames = bytearray()
        for n in range(fs_host * duration_host):
            t = n / fs_host
            fade = min(1.0, t / 0.05, (duration_host - t) / 0.05)
            value = round(32767 * amplitude * fade * math.sin(2 * math.pi * 440 * t))
            frames.extend(struct.pack("<hh", value, value))
        wav.writeframes(frames)

    remote = "/home/ubuntu/kr260_axil_dma/" + OUT.name
    run("mkdir -p " + remote + " && chown ubuntu:ubuntu " + remote, "mkdir", True)
    record_cmd = TOOL + " record -n 288000 -o " + remote + "/capture -B 24" + flags
    recording = start(record_cmd, root=True, timeout=25)
    launch_time = time.time()
    player = subprocess.Popen(["paplay", "--device=" + sink, "--volume=65536",
                               str(stimulus)])
    print("RECORDING_AND_PLAYING", flush=True)
    finish(recording, "record")
    if player.wait(timeout=20):
        raise RuntimeError("Host playback failed")
    player = None
    status = run(TOOL + " status" + flags, "status_after", True)
    assert "wav_record_ovf=0" in status and "live_faults=0x0" in status
    assert "capture_drop_count=0" in status
    sftp = client.open_sftp()
    for side in ("left", "right"):
        sftp.get(remote + "/capture_" + side,
                 str(OUT / (("ref_mic" if side == "left" else "err_mic") + ".wav")))
    sftp.close()
    (OUT / "metadata.json").write_text(json.dumps({
        "board": HOST, "app": "kr260_axil_dma_drain", "uio": devices,
        "host_sink": sink, "host_tone_hz": 440, "host_amplitude_fs": amplitude,
        "host_playback_s": duration_host, "board_capture_s": 12,
        "host_playback_launch_unix": launch_time, "remote": remote,
        "anc_enabled": False,
        "timing": "Host playback and board recording start independently; ADC channels share the same clock."
    }, indent=2) + "\n")
    print("CAPTURE_COMPLETE", flush=True)
finally:
    if player is not None and player.poll() is None:
        player.terminate()
        player.wait(timeout=5)
    client.close()
