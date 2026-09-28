#!/usr/bin/env python3
"""Repeat the 300 Hz KR260/host electrical ANC loop; see adjacent README notes."""

import argparse
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import threading
import time

import numpy as np
import paramiko
from scipy.io import wavfile


RATE = 48000
BLOCK = 240
BOARD_RATE = 24000
TONE_HZ = 300


def parse_args():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--board", default="192.168.2.224")
    p.add_argument("--user", default="ubuntu")
    p.add_argument("--password", default=os.environ.get("KR260_SSH_PASSWORD"),
                   help="board SSH/sudo password; preferably set KR260_SSH_PASSWORD")
    p.add_argument("--source", default="alsa_input.pci-0000_00_1f.3.analog-stereo")
    p.add_argument("--sink", default="alsa_output.pci-0000_00_1f.3.analog-stereo")
    p.add_argument("--tool", default="/home/ubuntu/kr260_axil_dma/gain_test/kr260_anc_tool")
    p.add_argument("--regs", default="/dev/uio6")
    p.add_argument("--dma", default="/dev/uio5")
    p.add_argument("--identify-seconds", type=int, default=30)
    p.add_argument("--anc-seconds", type=int, default=12)
    p.add_argument("--ref-gain", type=float, default=1.6)
    p.add_argument("--err-gain", type=float, default=4.0)
    p.add_argument("--output-gain", type=int, default=4194304)
    p.add_argument("--out", type=Path, default=Path("cable_tone_repeat"))
    args = p.parse_args()
    if not args.password:
        p.error("set KR260_SSH_PASSWORD or pass --password")
    if args.identify_seconds < 2 or not 4 <= args.anc_seconds <= 24:
        p.error("identify-seconds must be >=2; anc-seconds must be 4..24 (30 s total capture)")
    if args.out.exists():
        p.error(f"output directory already exists: {args.out}")
    return args


def read_exact(stream, count):
    data = bytearray()
    while len(data) < count:
        chunk = os.read(stream.fileno(), count - len(data))
        if not chunk:
            raise EOFError("host audio capture ended")
        data.extend(chunk)
    return bytes(data)


class HostBridge:
    def __init__(self, args):
        self.args = args
        self.stop = threading.Event()
        self.mode = "identify"
        self.blocks = 0
        self.capture_peak = 0
        self.error = None
        self.thread = threading.Thread(target=self.run, daemon=True)

    def start(self):
        self.thread.start()

    def close(self):
        self.stop.set()
        if self.thread.ident is not None:
            self.thread.join(timeout=3)

    def check(self):
        if self.error:
            raise RuntimeError(f"host audio bridge failed: {self.error}")
        if not self.thread.is_alive():
            raise RuntimeError("host audio bridge stopped")

    def run(self):
        rec = play = None
        try:
            rec = subprocess.Popen(["parec", "--raw", "--format=s16le",
                                    f"--rate={RATE}", "--channels=1", "--latency-msec=5",
                                    f"--device={self.args.source}"], stdout=subprocess.PIPE,
                                   stderr=subprocess.DEVNULL)
            play = subprocess.Popen(["pacat", "--playback", "--raw", "--format=s16le",
                                     f"--rate={RATE}", "--channels=2", "--latency-msec=5",
                                     f"--device={self.args.sink}"], stdin=subprocess.PIPE,
                                    stderr=subprocess.DEVNULL)
            frame = 0
            while not self.stop.is_set():
                y = np.frombuffer(read_exact(rec.stdout, 2 * BLOCK), dtype="<i2").astype(np.int32)
                self.capture_peak = max(self.capture_peak, int(np.max(np.abs(y))))
                out = np.empty((BLOCK, 2), dtype="<i2")
                if self.mode == "live":
                    t = (np.arange(BLOCK) + frame) / RATE
                    x = np.rint(9000 * np.sin(2 * np.pi * TONE_HZ * t)).astype(np.int32)
                    d = np.rint(3600 * np.sin(2 * np.pi * TONE_HZ * (t - 0.030))).astype(np.int32)
                    out[:, 0] = x
                    out[:, 1] = np.clip(d + y, -32768, 32767)
                else:
                    out[:, 0] = 0
                    out[:, 1] = np.clip(-y, -32768, 32767)
                play.stdin.write(out.tobytes())
                play.stdin.flush()
                frame += BLOCK
                self.blocks += 1
        except Exception as exc:
            if not self.stop.is_set():
                self.error = repr(exc)
        finally:
            for proc in (rec, play):
                if proc is not None:
                    proc.terminate()
                    try:
                        proc.wait(timeout=2)
                    except subprocess.TimeoutExpired:
                        proc.kill()


def board_command(ssh, args, words, log_path, timeout):
    command = shlex.join([args.tool, *words, "-r", args.regs, "-u", args.dma])
    stdin, stdout, stderr = ssh.exec_command("sudo -S -p '' " + command, timeout=timeout)
    stdin.write(args.password + "\n")
    stdin.flush()
    stdin.channel.shutdown_write()
    output = stdout.read().decode(errors="replace")
    error = stderr.read().decode(errors="replace")
    rc = stdout.channel.recv_exit_status()
    log_path.write_text(f"$ {command}\nexit={rc}\n{output}\n{error}")
    print(f"{words[0]}: exit={rc}; log={log_path}", flush=True)
    if rc:
        raise RuntimeError(f"board {words[0]} failed: {error[-500:] or output[-500:]}")
    return output + error


def measure(path, anc_seconds):
    rate, samples = wavfile.read(path)
    if rate != BOARD_RATE or samples.ndim != 1 or samples.dtype != np.int32:
        raise RuntimeError(f"unexpected WAV format: {path}: {rate}, {samples.shape}, {samples.dtype}")
    signal = samples.astype(np.float64) / 2147483648.0
    kernel = np.exp(-2j * np.pi * TONE_HZ * np.arange(rate) / rate)

    def one(second):
        chunk = signal[second * rate:(second + 1) * rate]
        if len(chunk) != rate:
            raise RuntimeError(f"short WAV: {path}")
        return 2 * abs(np.dot(chunk, kernel)) / rate

    return (np.mean([one(i) for i in (1, 2)]),
            np.mean([one(i) for i in range(anc_seconds - 1, anc_seconds + 3)]),
            np.mean([one(i) for i in (anc_seconds + 4, anc_seconds + 5)]),
            float(np.max(np.abs(signal))))


def main():
    args = parse_args()
    args.out.mkdir(parents=True)
    bridge = HostBridge(args)
    ssh = paramiko.SSHClient()
    ssh.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    try:
        ssh.connect(args.board, username=args.user, password=args.password, timeout=10,
                    look_for_keys=False, allow_agent=False)
        common = ["-g", str(args.output_gain), "--ref-gain", str(args.ref_gain),
                  "--err-gain", str(args.err_gain)]
        board_command(ssh, args, ["status"], args.out / "status.log", 10)
        board_command(ssh, args, ["selftest"], args.out / "selftest.log", 10)
        bridge.start()
        time.sleep(2)
        bridge.check()
        remote_shat = "/tmp/cable_tone_repeat_shat.hex"
        id_output = board_command(ssh, args, ["identify", "-t", str(args.identify_seconds),
                                              "-o", remote_shat, *common],
                                  args.out / "identify.log", args.identify_seconds + 15)
        bridge.check()
        peaks = re.findall(r"dac_peak_q23=(\d+)", id_output)
        faults = re.findall(r"live_faults=0x([0-9a-fA-F]+)", id_output)
        if not peaks or max(map(int, peaks)) == 0 or not faults or int(faults[-1], 16):
            raise RuntimeError("identification DAC peak/fault check failed; inspect identify.log")
        sftp = ssh.open_sftp()
        try:
            sftp.get(remote_shat, str(args.out / "shat.hex"))
        finally:
            sftp.close()
        bridge.mode = "live"
        time.sleep(2)
        bridge.check()
        remote_base = "/tmp/cable_tone_repeat"
        board_command(ssh, args, ["live-record", "-t", str(args.anc_seconds),
                                  "-s", remote_shat, "-o", remote_base, *common],
                      args.out / "live-record.log", args.anc_seconds + 20)
        bridge.check()
        sftp = ssh.open_sftp()
        try:
            for suffix, local in (("left.wav", "reference.wav"),
                                  ("right.wav", "error.wav"),
                                  ("markers.txt", "markers.txt")):
                sftp.get(remote_base + "_" + suffix, str(args.out / local))
        finally:
            sftp.close()
        ref = measure(args.out / "reference.wav", args.anc_seconds)
        err = measure(args.out / "error.wav", args.anc_seconds)
        reduction = 20 * np.log10(err[0] / err[1]) if err[1] else float("inf")
        report = (f"300 Hz error amplitude off/on/off: {err[0]:.9g} / {err[1]:.9g} / {err[2]:.9g}\n"
                  f"300 Hz reference amplitude off/on/off: {ref[0]:.9g} / {ref[1]:.9g} / {ref[2]:.9g}\n"
                  f"Tone reduction: {reduction:.3f} dB\n"
                  f"Raw WAV absolute peaks reference/error: {ref[3]:.6g} / {err[3]:.6g}\n"
                  f"Host DAC capture peak: {bridge.capture_peak}/32768; blocks: {bridge.blocks}\n"
                  f"Board gains ref={args.ref_gain}, err={args.err_gain}, output_q23={args.output_gain}\n")
        (args.out / "summary.txt").write_text(report)
        print(report, end="", flush=True)
    finally:
        bridge.close()
        ssh.close()
        if bridge.error:
            print(f"Host audio bridge error: {bridge.error}", file=sys.stderr)


if __name__ == "__main__":
    main()
