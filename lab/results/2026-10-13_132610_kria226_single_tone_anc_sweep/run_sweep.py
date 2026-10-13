"""Run separate live ANC captures for nine host-speaker sine tones."""

import hashlib
import json
import math
import re
import shlex
import struct
import subprocess
import sys
import time
import wave
from pathlib import Path

import numpy as np
import paramiko


FREQUENCIES = (200, 300, 400, 500, 600, 700, 800, 900, 1000)
HOST_RATE = 24000
BOARD_RATE = 24000
HOST_PEAK = 0.06
ANC_SECONDS = 12
GAIN_Q23 = -2097152
INPUT_GAIN = 0.5
TOOL = "/home/ubuntu/kr260_axil_dma/drain_test/kr260_anc_tool"
SHAT = Path("/data/fxlms/lab/results/2026-10-13_130219_kria226_path_identification_25pct_volume_adjusted/id_1_shat.hex")
out = Path(sys.argv[1]).resolve()
assert out.is_dir()
(out / "run_sweep.py").write_text(Path(__file__).read_text())
password = re.search(r"`ubuntu`/`([^`]+)`", Path("/data/fxlms/AGENTS.md").read_text()).group(1)
sink = subprocess.check_output(["pactl", "get-default-sink"], text=True).strip()
assert sink == "alsa_output.pci-0000_00_1f.3.analog-stereo"
assert subprocess.check_output(["pactl", "get-sink-mute", sink], text=True).strip().endswith("no")
(out / "host_sink.txt").write_text(subprocess.check_output(["pactl", "list", "sinks"], text=True))

client = paramiko.SSHClient()
client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
client.connect("192.168.2.226", username="ubuntu", password=password,
               look_for_keys=False, allow_agent=False, timeout=15)


def run(command, label, root=False):
    actual = "sudo -S -p '' bash -c " + shlex.quote(command) if root else command
    stdin, stdout, stderr = client.exec_command(actual, timeout=50)
    if root:
        stdin.write(password + "\n")
        stdin.flush()
    result = stdout.read().decode() + stderr.read().decode()
    code = stdout.channel.recv_exit_status()
    (out / f"{label}.log").write_text(result)
    if code:
        raise RuntimeError(f"{label} failed ({code}): {result}")
    return result


def read_pcm24(path):
    with wave.open(str(path), "rb") as wav:
        assert (wav.getnchannels(), wav.getsampwidth(), wav.getframerate()) == (1, 3, BOARD_RATE)
        frames = wav.getnframes()
        raw = np.frombuffer(wav.readframes(frames), dtype=np.uint8).reshape(-1, 3)
    unsigned = raw[:, 0].astype(np.int32) | (raw[:, 1].astype(np.int32) << 8) | (raw[:, 2].astype(np.int32) << 16)
    return ((unsigned ^ 0x800000) - 0x800000).astype(np.float64) / 8388608.0


def signal_metrics(values, frequency):
    centered = values - values.mean()
    n = np.arange(len(values), dtype=np.float64)
    phase = 2 * math.pi * frequency / BOARD_RATE * n
    tone = 2 * math.hypot(float(np.dot(centered, np.cos(phase))),
                          float(np.dot(centered, np.sin(phase)))) / len(values)
    return {"ac_rms_fs": float(np.sqrt(np.mean(centered * centered))),
            "tone_amplitude_fs": tone}


def db_ratio(before, after):
    return 20 * math.log10(before / after) if before > 0 and after > 0 else None


def make_tone(path, frequency):
    n = np.arange(HOST_RATE * 30, dtype=np.float64)
    fade = np.minimum.reduce((np.ones_like(n), n / (HOST_RATE * 0.05),
                              (len(n) - 1 - n) / (HOST_RATE * 0.05)))
    samples = np.rint(32767 * HOST_PEAK * fade * np.sin(2 * math.pi * frequency * n / HOST_RATE)).astype("<i2")
    stereo = np.repeat(samples[:, None], 2, axis=1)
    with wave.open(str(path), "wb") as wav:
        wav.setnchannels(2)
        wav.setsampwidth(2)
        wav.setframerate(HOST_RATE)
        wav.writeframes(stereo.tobytes())


summary = {
    "board": "192.168.2.226",
    "host_sink": sink,
    "host_tone_peak_fraction": HOST_PEAK,
    "host_tone_duration_s": 30,
    "anc_seconds": ANC_SECONDS,
    "capture_seconds": ANC_SECONDS + 6,
    "output_gain_q23": GAIN_Q23,
    "input_gains": {"ref": INPUT_GAIN, "err": INPUT_GAIN},
    "shat_source": str(SHAT),
    "shat_sha256": hashlib.sha256(SHAT.read_bytes()).hexdigest(),
    "frequencies_hz": list(FREQUENCIES),
    "trials": [],
}

try:
    assert run("hostname", "hostname").strip() == "kria"
    assert not run("pgrep -x kr260_anc_tool || true", "idle").strip()
    names = run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done', "uio")
    devices = {line.split(maxsplit=1)[1]: "/dev/" + line.split("/")[4] for line in names.splitlines()}
    reg = devices["kr260_axil_regs"]
    dma = devices["dma"]
    flags = f" -r {reg} -u {dma}"
    status = run(TOOL + " status" + flags, "status_before", True)
    assert "record_caps=0x52454332" in status and "audio_clk_locked=1" in status
    assert "SELFTEST_PASS" in run(TOOL + " selftest" + flags, "selftest", True)
    remote = "/home/ubuntu/kr260_axil_dma/single_tone_sweep_" + time.strftime("%Y-%m-%d_%H%M%S")
    run("mkdir " + shlex.quote(remote), "mkdir")
    summary["remote_directory"] = remote
    sftp = client.open_sftp()
    sftp.put(str(SHAT), remote + "/shat.hex")
    (out / "shat.hex").write_bytes(SHAT.read_bytes())

    for frequency in FREQUENCIES:
        print(f"START_TONE {frequency}", flush=True)
        tone_path = Path(f"/tmp/fxlms_sweep_tone_{frequency}.wav")
        make_tone(tone_path, frequency)
        player = subprocess.Popen(["paplay", "--device=" + sink, "--volume=65536", str(tone_path)])
        try:
            time.sleep(0.5)
            prefix = remote + f"/{frequency}hz"
            run(TOOL + f" record -n 24000 -B 24 -o {prefix}_preflight" + flags,
                f"preflight_{frequency}", True)
            preflight = {}
            for side in ("left", "right"):
                path = out / f"{frequency}hz_preflight_{side}.wav"
                sftp.get(f"{prefix}_preflight_{side}", str(path))
                values = read_pcm24(path)
                assert len(values) == BOARD_RATE
                clipped = int(np.count_nonzero((values >= 8388607 / 8388608) | (values <= -1)))
                m = signal_metrics(values, frequency)
                m.update({"peak_fs": float(np.max(np.abs(values))), "clipped_samples": clipped})
                preflight[side] = m
                assert clipped == 0 and m["tone_amplitude_fs"] > 0.0003, f"weak/clipped {side} at {frequency} Hz"
            run(TOOL + f" live-record -t {ANC_SECONDS} -s {remote}/shat.hex -o {prefix}_anc"
                + f" -g {GAIN_Q23} --ref-gain {INPUT_GAIN} --err-gain {INPUT_GAIN}" + flags,
                f"live_record_{frequency}", True)
            assert player.poll() is None, f"host tone ended before capture at {frequency} Hz"
            status = run(TOOL + " status" + flags, f"status_{frequency}", True)
            assert "live_faults=0x0" in status and "wav_record_ovf=0" in status and "capture_drop_count=0" in status
            for side in ("left", "right"):
                sftp.get(f"{prefix}_anc_{side}.wav", str(out / f"{frequency}hz_{side}.wav"))
            sftp.get(f"{prefix}_anc_markers.txt", str(out / f"{frequency}hz_markers.txt"))
        finally:
            if player.poll() is None:
                player.terminate()
            player.wait(timeout=5)

        markers = dict(line.split("=", 1) for line in (out / f"{frequency}hz_markers.txt").read_text().splitlines())
        markers = {key: int(value) for key, value in markers.items()}
        assert markers["sample_rate"] == BOARD_RATE and markers["frames"] == (ANC_SECONDS + 6) * BOARD_RATE
        first, last = markers["anc_first_frame"], markers["anc_last_frame"]
        windows = {
            "off_before": (first - int(2.5 * BOARD_RATE), first - int(0.5 * BOARD_RATE)),
            "on_late": (last - int(2.5 * BOARD_RATE), last - int(0.5 * BOARD_RATE)),
            "off_after": (last + int(0.5 * BOARD_RATE), last + int(2.5 * BOARD_RATE)),
        }
        channels = {}
        values_by_side = {}
        for side in ("left", "right"):
            values = read_pcm24(out / f"{frequency}hz_{side}.wav")
            assert len(values) == markers["frames"]
            values_by_side[side] = values
            channel = {name: signal_metrics(values[a:b], frequency) for name, (a, b) in windows.items()}
            channel["peak_fs"] = float(np.max(np.abs(values)))
            channel["clipped_samples"] = int(np.count_nonzero((values >= 8388607 / 8388608) | (values <= -1)))
            assert channel["clipped_samples"] == 0
            channels[side] = channel
        error = channels["right"]
        ref = channels["left"]
        a, b = windows["off_before"]
        trial = {
            "frequency_hz": frequency,
            "markers": markers,
            "preflight": preflight,
            "channels": channels,
            "error_tone_reduction_db": db_ratio(error["off_before"]["tone_amplitude_fs"], error["on_late"]["tone_amplitude_fs"]),
            "error_ac_rms_reduction_db": db_ratio(error["off_before"]["ac_rms_fs"], error["on_late"]["ac_rms_fs"]),
            "error_post_vs_pre_tone_db": db_ratio(error["off_after"]["tone_amplitude_fs"], error["off_before"]["tone_amplitude_fs"]),
            "reference_tone_change_db": db_ratio(ref["off_before"]["tone_amplitude_fs"], ref["on_late"]["tone_amplitude_fs"]),
            "off_window_channel_correlation": float(np.corrcoef(values_by_side["left"][a:b], values_by_side["right"][a:b])[0, 1]),
            "valid_transport": True,
        }
        summary["trials"].append(trial)
        (out / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
        print(f"TONE_DONE {frequency} tone_reduction_db={trial['error_tone_reduction_db']:.3f}"
              f" ac_rms_reduction_db={trial['error_ac_rms_reduction_db']:.3f}"
              f" baseline_shift_db={trial['error_post_vs_pre_tone_db']:.3f}", flush=True)
    sftp.close()
    print("SWEEP_COMPLETE", out, flush=True)
finally:
    client.close()
