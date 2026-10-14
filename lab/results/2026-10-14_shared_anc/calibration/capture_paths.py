"""Run the same bounded noise2 trial on the legacy FxLMS core; stop on any guard or clipping.

Run with /usr/bin/python3 from the host, with board/network/audio access.
Physical speaker controls are unchanged; host master is explicitly restored to 75%. The noise pattern is 6% PCM
peak, as in the previous sweep. Existing summary.json prevents overwriting a run.
"""
import os
for key in ('OPENSSL_CONF', 'OPENSSL_ENGINES', 'OPENSSL_MODULES'):
    os.environ.pop(key, None)
import hashlib
import json
import re
import shlex
import subprocess
import sys
import time
import wave
from pathlib import Path
import numpy as np
import paramiko
from scipy.signal import welch

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
HOST = '192.168.2.226'
TOOL = '/home/ubuntu/kr260_axil_dma/engine3_test/kr260_anc_tool'
REMOTE = '/home/ubuntu/kr260_axil_dma/shared_calibration_' + time.strftime('%Y%m%d_%H%M%S')
FS = 24000
PLAN = [('fxlms', 'live-record', 'fresh_id_shat.hex', -2097152, 65536)]
resume = '--resume' in sys.argv
assert resume or not (HERE/'summary.json').exists(), 'Use a fresh result directory or --resume'
pw = re.search(r'`ubuntu`/`([^`]+)`', (REPO/'AGENTS.md').read_text())[1]
c = paramiko.SSHClient()
c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
c.connect(HOST, username='ubuntu', password=pw, look_for_keys=False, allow_agent=False, timeout=15)

def run(cmd, label, root=False, timeout=60):
    i, o, e = c.exec_command("sudo -S -p '' bash -c " + shlex.quote(cmd) if root else cmd, timeout=timeout)
    if root:
        i.write(pw+'\n'); i.flush()
    data = o.read().decode()+e.read().decode()
    code = o.channel.recv_exit_status()
    i.close(); o.close(); e.close()
    (HERE/(label+'.txt')).write_text(data)
    if code:
        raise RuntimeError(f'{label} exit={code}: {data[-1500:]}')
    return data

def read_wav(path):
    with wave.open(str(path), 'rb') as w:
        assert (w.getnchannels(), w.getsampwidth(), w.getframerate()) == (1,3,FS)
        v = np.frombuffer(w.readframes(w.getnframes()), dtype=np.uint8).reshape(-1,3)
    n = v[:,0].astype(np.int32) | v[:,1].astype(np.int32)<<8 | v[:,2].astype(np.int32)<<16
    return ((n ^ 0x800000)-0x800000).astype(float)/8388608

def metrics(v, hz=None):
    result = {'rms':float(np.std(v)), 'peak':float(np.max(np.abs(v))),
              'clipped':int(np.count_nonzero(abs(v)>=0.9999))}
    if hz is not None:
        f, power = welch(v,FS,nperseg=FS)
        result['injected_band_rms'] = float(np.sqrt(power[(f>=180)&(f<=1000)].sum()))
        result['dominant_hz'] = float(f[np.argmax(power)])
    return result

def noise_pattern(path):
    source=REPO/'lab/results/2026-10-13_kria226_noise2_anc_ref_near_host/host_noise2.wav'
    path.write_bytes(source.read_bytes())
    with wave.open(str(path),'rb') as w:
        assert w.getframerate()==FS and w.getnframes()/FS>=40
    report['stimulus_source']=str(source)
    report['stimulus_sha256']=hashlib.sha256(path.read_bytes()).hexdigest()


player=None
report={'board':HOST,'remote':REMOTE,'paths':{},'captures':{}}
try:
    assert not run('pgrep -x kr260_anc_tool || true','idle').strip()
    names=run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done','uio')
    dev={v.split(maxsplit=1)[1]:'/dev/'+v.split('/')[4] for v in names.splitlines()}
    flags=' -r '+dev['kr260_axil_regs']+' -u '+dev['dma']
    status=run(TOOL+' status'+flags,'status_before',True)
    assert 'version=0x46584533 (ok)' in status
    run('mkdir -p '+REMOTE,'mkdir')
    sftp=c.open_sftp()
    if resume:
        previous=json.loads((HERE/'summary.json').read_text());report.update(previous);REMOTE=report['remote']
    for label in (() if resume else ('error','reference')):
        print('IDENTIFY',label,flush=True)
        command=TOOL+' identify-record -t 20 -g 262144 -l 65536 --ref-gain 0.5 --err-gain 0.5 -o '+REMOTE+'/'+label+flags
        if label=='reference':command+=' --id-reference'
        output=run(command,label+'_id',True)
        assert 'ID_RECORD_PASS' in output
        for suffix in ('left.wav','right.wav','markers.txt','shat.hex'):
            sftp.get(REMOTE+'/'+label+'_'+suffix,str(HERE/(label+'_'+suffix)))
        report['paths'][label]={side:metrics(read_wav(HERE/(label+'_'+side+'.wav'))) for side in ('left','right')}
        assert all(v['clipped']==0 and v['peak']<.8 for v in report['paths'][label].values()),report['paths'][label]
    sink=subprocess.check_output(['pactl','get-default-sink'],text=True).strip()
    assert sink=='alsa_output.pci-0000_00_1f.3.analog-stereo'
    assert subprocess.run(['pgrep','-x','paplay'],capture_output=True).returncode==1
    volume=subprocess.check_output(['pactl','get-sink-volume',sink],text=True)
    report['volume_before']=volume
    subprocess.run(['pactl','set-sink-volume',sink,'75%'],check=True)
    volume=subprocess.check_output(['pactl','get-sink-volume',sink],text=True);assert '75%' in volume
    report['host_volume']=volume
    noise_pattern(HERE/'host_noise2.wav')
    player=subprocess.Popen(['paplay','--device='+sink,'--volume=65536',str(HERE/'host_noise2.wav')]);time.sleep(.5)
    subprocess.run(['pactl','set-sink-volume',sink,'75%'],check=True);time.sleep(1.5)
    (HERE/'sink_inputs_during.txt').write_text(subprocess.check_output(['pactl','list','sink-inputs'],text=True))
    for label in ('train','validation'):
        volume=subprocess.check_output(['pactl','get-sink-volume',sink],text=True);assert '75%' in volume
        (HERE/(label+'_volume.txt')).write_text(volume)
        run(TOOL+' record -n 240000 -B 24 -o '+REMOTE+'/'+label+flags,label,True)
        report['captures'][label]={}
        for side in ('left','right'):
            dest=HERE/(label+'_'+side+'.wav');sftp.get(REMOTE+'/'+label+'_'+side,str(dest))
            report['captures'][label][side]=metrics(read_wav(dest),0)
        assert all(v['clipped']==0 and v['peak']<.8 and v['injected_band_rms']>.0003 for v in report['captures'][label].values())
        assert player.poll() is None
    player.terminate();player.wait(timeout=5);player=None
    report['complete']=True
    run(TOOL+' status'+flags,'status_final',True)
finally:
    if player and player.poll() is None:player.terminate();player.wait(timeout=5)
    (HERE/'summary.json').write_text(json.dumps(report,indent=2)+'\n');c.close()
print('CALIBRATION_CAPTURE_COMPLETE',flush=True)
