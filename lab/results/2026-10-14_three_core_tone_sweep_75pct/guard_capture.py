"""Board-side wrapper: bound duration and latch DAC mute if a peak exceeds limit.

Only the documented gain/mute registers are written. No reset or DMA changes
while recording. A guarded capture is diagnostic, not a valid ANC benchmark.
The ADC peak register measures reference only; it cannot protect the error ADC.
"""
import argparse
import json
import mmap
import struct
import subprocess
import time

p = argparse.ArgumentParser()
p.add_argument('--uio', required=True)
p.add_argument('--report', required=True)
p.add_argument('--dac-limit', type=int, required=True)
p.add_argument('command', nargs=argparse.REMAINDER)
a = p.parse_args()
command = a.command[1:] if a.command[0] == '--' else a.command
with open(a.uio, 'r+b', buffering=0) as f:
    m = mmap.mmap(f.fileno(), 4096)
    rd = lambda off: struct.unpack_from('<I', m, off)[0]
    wr = lambda off, value: struct.pack_into('<I', m, off, value)
    assert rd(0x40) == 0x46584531
    started = time.monotonic()
    proc = subprocess.Popen(command)
    report = {'dac_limit_q23': a.dac_limit, 'tripped': False,
              'max_dac_peak_q23': 0, 'max_ref_peak_q23': 0}
    try:
        while proc.poll() is None:
            elapsed = time.monotonic() - started
            dac, ref = rd(0x54), rd(0x50)
            report['max_dac_peak_q23'] = max(report['max_dac_peak_q23'], dac)
            report['max_ref_peak_q23'] = max(report['max_ref_peak_q23'], ref)
            if not report['tripped'] and (dac >= a.dac_limit or elapsed > 40):
                report.update(tripped=True, trip_seconds=elapsed,
                              reason='DAC peak' if dac >= a.dac_limit else 'timeout')
            if report['tripped']:
                wr(0x10, 0)
                wr(0x14, 1)
            if elapsed > 45:
                proc.terminate()
                break
            time.sleep(0.02)
        report['exit_code'] = proc.wait(timeout=5)
    finally:
        wr(0x10, 0)
        wr(0x14, 1)
        if proc.poll() is None:
            proc.kill()
            proc.wait()
        report['elapsed_seconds'] = time.monotonic() - started
        with open(a.report, 'w') as out:
            json.dump(report, out, indent=2)
        m.close()
    print('GUARD', json.dumps(report), flush=True)
    raise SystemExit(report['exit_code'])
