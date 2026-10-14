"""Fresh secondary-path ID followed by a host-speaker acoustic ANC capture."""
import json
import math
import re
import shlex
import subprocess
import wave
from pathlib import Path

import paramiko

ROOT = Path("/data/fxlms")
OUT = Path(__file__).resolve().parent
HOST = "192.168.2.226"
TOOL = "/home/ubuntu/kr260_axil_dma/drain_test/kr260_anc_tool"
PASSWORD = re.search(r"`ubuntu`/`([^`]+)`", (ROOT / "AGENTS.md").read_text()).group(1)
STIMULUS = OUT / "host_noise2.wav"
assert STIMULUS.exists()

client = paramiko.SSHClient()
client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
client.connect(HOST, username="ubuntu", password=PASSWORD,
               look_for_keys=False, allow_agent=False, timeout=10)


def start(cmd, sudo=False, timeout=55):
    full = "sudo -S -p '' bash -c " + shlex.quote(cmd) if sudo else cmd
    stdin, stdout, stderr = client.exec_command(full, timeout=timeout)
    if sudo:
        stdin.write(PASSWORD + "\n")
        stdin.flush()
    return stdout, stderr


def finish(pair, name):
    stdout, stderr = pair
    output = stdout.read().decode() + stderr.read().decode()
    rc = stdout.channel.recv_exit_status()
    (OUT / (name + ".log")).write_text(output)
    print(name, "rc", rc, output.strip()[:550], flush=True)
    if rc:
        raise RuntimeError((name, rc))
    return output


def run(cmd, name, sudo=False):
    return finish(start(cmd, sudo), name)


def read_mono_24(path):
    with wave.open(str(path), "rb") as wav:
        assert wav.getnchannels() == 1 and wav.getsampwidth() == 3
        assert wav.getframerate() == 24000
        raw = wav.readframes(wav.getnframes())
    return [int.from_bytes(raw[i:i + 3], "little", signed=True)
            for i in range(0, len(raw), 3)]


player = None
try:
    uio = run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done', "uio")
    devices = {line.split(maxsplit=1)[1]: "/dev/" + line.split("/")[4]
               for line in uio.splitlines()}
    flags = " -r " + devices["kr260_axil_regs"] + " -u " + devices["dma"]
    input_flags = " --ref-gain 0.5 --err-gain 0.5"
    active = run("pgrep -af '^(/home/ubuntu/.*/(kr260_anc_tool|tool)) "
                 "(identify|identify-record|live|live-record|play|wav-loopback)' || true",
                 "active_processes")
    assert not active.strip(), "Another board audio operation is active"
    status = run(TOOL + " status" + flags, "status_before", True)
    assert "version=0x46584c31 (ok)" in status
    assert "audio_clk_locked=1" in status and "record_caps=0x52454332" in status
    assert "u_dma_buf" in run("lsmod | grep u_dma_buf", "udmabuf")
    assert "SELFTEST_PASS" in run(TOOL + " selftest" + flags, "selftest", True)

    remote = "/home/ubuntu/kr260_axil_dma/" + OUT.name
    run("mkdir -p " + remote + " && chown ubuntu:ubuntu " + remote, "mkdir", True)
    sftp = client.open_sftp()

    # Keep the host noise speaker quiet until secondary-path identification ends.
    id_result = run(TOOL + " identify-record -t 20 -g 2097152 -o " +
                    remote + "/fresh_id" + input_flags + flags, "fresh_id", True)
    assert "ID_RECORD_PASS" in id_result and "record_overflow=0" in id_result
    for suffix in ("left.wav", "right.wav", "shat.hex", "markers.txt"):
        sftp.get(remote + "/fresh_id_" + suffix, str(OUT / ("fresh_id_" + suffix)))
    for side in ("left", "right"):
        values = read_mono_24(OUT / ("fresh_id_" + side + ".wav"))
        assert len(values) == 624000
        assert not any(v in (-8388608, 8388607) for v in values), "ID ADC clipped"
    assert any(int(line, 16) != 0 for line in (OUT / "fresh_id_shat.hex").read_text().splitlines())

    sink = subprocess.check_output(["pactl", "get-default-sink"], text=True).strip()
    (OUT / "host_sink.txt").write_text(
        subprocess.check_output(["pactl", "list", "sinks"], text=True))
    player = subprocess.Popen(["paplay", "--device=" + sink, "--volume=65536",
                               str(STIMULUS)])
    print("HOST_NOISE_STARTED", flush=True)
    try:
        run(TOOL + " record -n 72000 -o " + remote + "/preflight -B 24" +
            flags, "preflight", True)
        preflight = {}
        for side in ("left", "right"):
            path = OUT / ("preflight_" + side + ".wav")
            sftp.get(remote + "/preflight_" + side, str(path))
            values = read_mono_24(path)
            peak = max(abs(v) for v in values) / 8388608
            ac = values[24000:48000]
            mean = sum(ac) / len(ac)
            rms = math.sqrt(sum((v - mean) ** 2 for v in ac) / len(ac)) / 8388608
            preflight[side] = {"peak_fs": peak, "ac_rms_fs": rms}
            assert peak < 0.9 and rms > 0.0003, (side, peak, rms)
        (OUT / "preflight.json").write_text(json.dumps(preflight, indent=2) + "\n")
        print("PREFLIGHT", json.dumps(preflight), flush=True)
        gain = -2097152
        run(TOOL + " live-record -t 24 -s " + remote +
            "/fresh_id_shat.hex -o " + remote + "/anc -g " + str(gain) +
            input_flags + flags, "live_record", True)
    finally:
        if player.poll() is None:
            player.terminate()
        player.wait(timeout=8)
        player = None
        print("HOST_NOISE_STOPPED", flush=True)

    status = run(TOOL + " status" + flags, "status_after", True)
    assert "live_faults=0x0" in status and "wav_record_ovf=0" in status
    assert "capture_drop_count=0" in status
    for src, dst in (("anc_left.wav", "ref_mic.wav"),
                     ("anc_right.wav", "err_mic.wav"),
                     ("anc_markers.txt", "markers.txt")):
        sftp.get(remote + "/" + src, str(OUT / dst))
    sftp.close()

    markers = dict(line.split("=", 1) for line in (OUT / "markers.txt").read_text().splitlines())
    markers = {k: int(v) for k, v in markers.items()}
    assert markers["sample_rate"] == 24000 and markers["frames"] == 720000
    assert 0 < markers["anc_first_frame"] < markers["anc_last_frame"] < 720000
    channels = {}
    for name in ("ref_mic", "err_mic"):
        values = read_mono_24(OUT / (name + ".wav"))
        assert len(values) == 720000
        channels[name] = {
            "peak_fraction": max(abs(v) for v in values) / 8388608,
            "clipped_samples": sum(v in (-8388608, 8388607) for v in values),
        }
    report = {
        "board": HOST, "app": "kr260_axil_dma_drain", "uio": devices,
        "remote_directory": remote, "output_gain_q23": -2097152,
        "identification_gain_q23": 2097152, "ref_gain": 0.5, "err_gain": 0.5,
        "markers": markers, "stimulus": "host_noise2.wav",
        "stimulus_description": "300/440/600 Hz tones plus 180–1000 Hz Gaussian noise, 6% PCM peak",
        "reference_mic_moved_near_host_speaker": True,
        "preflight": preflight, "channels": channels,
        "valid_transport": True,
        "unclipped": all(channel["clipped_samples"] == 0 for channel in channels.values()),
    }
    (OUT / "capture.json").write_text(json.dumps(report, indent=2) + "\n")
    print("CAPTURE_COMPLETE", json.dumps(report, indent=2), flush=True)
finally:
    if player is not None and player.poll() is None:
        player.terminate()
        player.wait(timeout=8)
    client.close()
