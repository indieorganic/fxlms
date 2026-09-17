#!/usr/bin/env python3
"""Host-side orchestration for LAB_GUIDE.md section 7 step 6: start the
board's DMA `record` (kr260_anc_tool, via scripts/wav_record.sh) and play a
tone WAV on this host's own speaker, timed so the board's capture window
fully brackets the tone.

This coordinates two independent machines (this host + the KR260 board)
rather than two threads in one process, so margins here (default 2s lead/
trail) are deliberately more generous than e.g. wav-loopback's internal
20ms/300ms same-process margins.

Usage:
    KR260_SSH_PASSWORD=... ./run_pattern1_tone.py \\
        --host 192.168.1.132 --tone /path/to/capture_tone.wav \\
        --out-prefix capture_tone1 --local-outdir ./staging

Requires paramiko (see RUNBOOK.md section 2 for why: plain `ssh` can hang
on key-auth passphrase prompts in a non-interactive session) and a local
`paplay` or `aplay` on PATH for host-side playback.

The board password is intentionally NOT read from a CLI argument (visible
in shell history / process listings) -- set it via the KR260_SSH_PASSWORD
environment variable instead.
"""
import argparse
import os
import shutil
import subprocess
import sys
import time

try:
    import paramiko
except ImportError:
    sys.exit("paramiko is required (pip install paramiko) -- see RUNBOOK.md section 2")


def find_player():
    for candidate in ("paplay", "aplay"):
        if shutil.which(candidate):
            return candidate
    sys.exit("no local WAV player found on PATH (need paplay or aplay)")


def run_remote(client, command, timeout):
    """Runs `command` as root via the RUNBOOK.md section 2 sudo -S pattern,
    over a single non-blocking channel so the caller can do other work (here:
    sleep, then play the host tone) while it's running in the background."""
    password = os.environ["KR260_SSH_PASSWORD"]
    full = "echo " + password + " | sudo -S -p '' bash -c \"" + command.replace('"', '\\"') + "\" 2>&1"
    stdin, stdout, stderr = client.exec_command(full, timeout=timeout)
    return stdout


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--host", required=True, help="board IP, see RUNBOOK.md section 2")
    ap.add_argument("--user", default="ubuntu")
    ap.add_argument("--board-dir", default="/home/ubuntu/kr260_axil_dma",
                     help="deployed bundle root on the board (README.md's assumed layout)")
    ap.add_argument("--tone", required=True, help="local tone WAV to play (e.g. from gen_hwtest_tone_wav.m)")
    ap.add_argument("--out-prefix", default="capture_tone1",
                     help="board-relative output prefix for kr260_anc_tool record -o "
                          "(writes <prefix>_left.wav/_right.wav under --board-dir)")
    ap.add_argument("--local-outdir", default=".", help="where to sftp the two captured WAVs to")
    ap.add_argument("--tone-duration-s", type=float, required=True,
                     help="tone WAV's own duration -- must match what gen_hwtest_tone_wav.m generated")
    ap.add_argument("--lead-s", type=float, default=2.0)
    ap.add_argument("--trail-s", type=float, default=2.0)
    ap.add_argument("--bits", type=int, default=24, choices=(16, 24))
    ap.add_argument("--fs", type=int, default=24000)
    ap.add_argument("--record-timeout-s", type=float, default=None,
                     help="defaults to lead+duration+trail+30s margin; if record hangs past this "
                          "(S2MM_SR stuck at 0x0, a documented board-state issue -- RUNBOOK.md "
                          "section 7), this script gives up and tells you, it does NOT retry blindly")
    args = ap.parse_args()

    if "KR260_SSH_PASSWORD" not in os.environ:
        sys.exit("set KR260_SSH_PASSWORD in the environment first")
    if not os.path.isfile(args.tone):
        sys.exit(f"tone WAV not found: {args.tone}")
    player = find_player()

    frames = round((args.lead_s + args.tone_duration_s + args.trail_s) * args.fs)
    record_timeout = args.record_timeout_s
    if record_timeout is None:
        record_timeout = args.lead_s + args.tone_duration_s + args.trail_s + 30.0

    client = paramiko.SSHClient()
    client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    client.connect(args.host, username=args.user, password=os.environ["KR260_SSH_PASSWORD"], timeout=15)

    record_cmd = (
        f"cd {args.board_dir} && "
        f"bash scripts/wav_record.sh -o {args.out_prefix} -n {frames} -B {args.bits}"
    )
    print(f"starting board record: {frames} frames "
          f"({args.lead_s}s lead + {args.tone_duration_s}s tone + {args.trail_s}s trail)")
    record_stdout = run_remote(client, record_cmd, timeout=record_timeout)

    print(f"waiting {args.lead_s}s before playback...")
    time.sleep(args.lead_s)

    print(f"playing {args.tone} on host via {player}...")
    subprocess.run([player, args.tone], check=True)

    print("waiting for board record to finish...")
    try:
        out = record_stdout.read().decode()
        exit_status = record_stdout.channel.recv_exit_status()
    except Exception as e:
        print(f"** record did not complete within {record_timeout}s ({e}) -- this matches the "
              "documented S2MM DMA hang seen on this board; do NOT retry blindly, see "
              "RUNBOOK.md section 7. A physical power cycle is required to clear it.")
        client.close()
        sys.exit(1)
    print(out)
    if exit_status != 0 or "Recorded" not in out:
        print(f"** record exited {exit_status} without a clean 'Recorded ...' line -- inspect output above.")
        client.close()
        sys.exit(1)

    sftp = client.open_sftp()
    os.makedirs(args.local_outdir, exist_ok=True)
    for suffix in ("_left.wav", "_right.wav"):
        remote_path = f"{args.board_dir}/{args.out_prefix}{suffix}"
        local_path = os.path.join(args.local_outdir, f"{args.out_prefix}{suffix}")
        sftp.get(remote_path, local_path)
        print(f"pulled {remote_path} -> {local_path}")
    sftp.close()
    client.close()

    prefix_path = os.path.join(args.local_outdir, args.out_prefix)
    print(f"\ndone. In MATLAB: analyze_hwtest_pattern1_tone('{prefix_path}', '<shat.hex path>', <freq_hz>)")


if __name__ == "__main__":
    main()
