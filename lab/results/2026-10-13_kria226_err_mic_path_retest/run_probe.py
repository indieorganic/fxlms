"""Repeat the KR260 speaker/error-mic path test after a power cycle."""
import json
import math
import re
import shlex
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


def run(cmd, name, sudo=False, timeout=55):
    full = "sudo -S -p '' bash -c " + shlex.quote(cmd) if sudo else cmd
    stdin, stdout, stderr = client.exec_command(full, timeout=timeout)
    if sudo:
        stdin.write(PASSWORD + "\n")
        stdin.flush()
    result = stdout.read().decode() + stderr.read().decode()
    rc = stdout.channel.recv_exit_status()
    (OUT / (name + ".log")).write_text(result)
    print(name, "rc", rc, result.strip()[:500], flush=True)
    if rc:
        raise RuntimeError((name, rc))
    return result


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
    assert "record_caps=0x52454332" in run(TOOL + " status" + flags, "status_before", True)
    assert "u_dma_buf" in run("lsmod | grep u_dma_buf", "udmabuf")

    remote = "/home/ubuntu/kr260_axil_dma/" + OUT.name
    run("mkdir -p " + remote + " && chown ubuntu:ubuntu " + remote, "mkdir", True)
    sftp = client.open_sftp()

    # The WAV path bypasses the ANC output-gain register. Full-scale PCM peak
    # is 1/16; all tones use the same amplitude with 50 ms fades.
    fs = 24000
    freqs = [200, 300, 440, 500, 600, 700, 800, 1000]
    durations = [1] + [1] * len(freqs) + [1]
    amp = 0.0625
    stimulus = OUT / "speaker_probe.wav"
    with wave.open(str(stimulus), "wb") as wav:
        wav.setnchannels(2)
        wav.setsampwidth(3)
        wav.setframerate(fs)
        frames = bytearray()
        segment_start = 0
        for index, duration in enumerate(durations):
            hz = None if index in (0, len(durations) - 1) else freqs[index - 1]
            for n in range(duration * fs):
                t = n / fs
                fade = min(1.0, t / 0.05, (duration - t) / 0.05) if hz else 0.0
                value = round(8388607 * amp * fade * math.sin(2 * math.pi * hz * t)) if hz else 0
                sample = value.to_bytes(3, "little", signed=True)
                frames.extend(sample + sample)
            segment_start += duration
        wav.writeframes(frames)
    sftp.put(str(stimulus), remote + "/speaker_probe.wav")

    # Background/preflight first, then independent speaker probe with ANC off.
    run(TOOL + " record -n 24000 -o " + remote + "/background -B 24" + flags,
        "background", True)
    for side in ("left", "right"):
        sftp.get(remote + "/background_" + side, str(OUT / ("background_" + side + ".wav")))
    run(TOOL + " wav-loopback -i " + remote + "/speaker_probe.wav -o " +
        remote + "/speaker_path -B 24" + flags, "speaker_path", True)
    for side in ("left", "right"):
        sftp.get(remote + "/speaker_path_" + side, str(OUT / ("speaker_path_" + side + ".wav")))

    # Repeated hardware shat estimates, at the same accepted 0.25 gain.
    for index in range(1, 4):
        name = "id_" + str(index)
        result = run(TOOL + " identify-record -t 20 -g 2097152 -o " +
                     remote + "/" + name + flags, name, True)
        assert "ID_RECORD_PASS" in result
        for suffix in ("left.wav", "right.wav", "shat.hex", "markers.txt"):
            sftp.get(remote + "/" + name + "_" + suffix,
                     str(OUT / (name + "_" + suffix)))
    run(TOOL + " status" + flags, "status_after", True)
    (OUT / "metadata.json").write_text(json.dumps({
        "board": HOST, "app": "kr260_axil_dma_drain", "uio": devices,
        "speaker_probe_amp_fs": amp, "speaker_probe_frequencies_hz": freqs,
        "speaker_probe_seconds_each": 1, "id_gain_q23": 2097152,
        "input_gains": {"ref": 0.5, "err": 0.5},
        "remote": remote, "timestamp_local": time.strftime("%Y-%m-%d %H:%M:%S")
    }, indent=2) + "\n")
    sftp.close()
    print("CAPTURE_COMPLETE", flush=True)
finally:
    client.close()
