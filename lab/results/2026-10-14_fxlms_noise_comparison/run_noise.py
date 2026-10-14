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
REPO = HERE.parents[2]
HOST = '192.168.2.226'
TOOL = '/home/ubuntu/kr260_axil_dma/engine2_test/kr260_anc_tool'
REMOTE = '/home/ubuntu/kr260_axil_dma/fxlms_noise_' + time.strftime('%Y%m%d_%H%M%S')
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


player = None
flags = None
report = {'board':HOST, 'remote_directory':REMOTE, 'host_noise_peak_fs':0.06,
          'sample_rate':FS, 'anc_seconds':24, 'baseline_seconds_each':3,
          'ref_gain':0.5, 'err_gain':0.5, 'trials':[],
          'plan':[dict(zip(('core','command','coefficients','gain_q23','limiter_q23'),x)) for x in PLAN]}
if resume:
    report = json.loads((HERE/'summary.json').read_text())
    REMOTE = report['remote_directory']
def save():
    (HERE/'summary.json').write_text(json.dumps(report,indent=2)+'\n')

try:
    assert not run('pgrep -x kr260_anc_tool || true','idle').strip()
    assert subprocess.run(['pgrep','-x','paplay'], capture_output=True).returncode == 1
    sink = subprocess.check_output(['pactl','get-default-sink'],text=True).strip()
    assert sink == 'alsa_output.pci-0000_00_1f.3.analog-stereo'
    assert subprocess.check_output(['pactl','get-sink-mute',sink],text=True).strip().endswith('no')
    report['sink'] = sink
    report['volume_before']=subprocess.check_output(['pactl','get-sink-volume',sink],text=True).strip()
    subprocess.run(['pactl','set-sink-volume',sink,'75%'],check=True)
    report['volume_after_set']=subprocess.check_output(['pactl','get-sink-volume',sink],text=True).strip()
    assert '75%' in report['volume_after_set']
    print('HOST_VOLUME',report['volume_after_set'],flush=True)
    (HERE/'host_sink_before.txt').write_text(subprocess.check_output(['pactl','list','sinks'],text=True))
    run('xmutil listapps','apps',True)
    names = run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done','uio')
    devices = {s.split(maxsplit=1)[1]:'/dev/'+s.split('/')[4] for s in names.splitlines()}
    flags = f" -r {devices['kr260_axil_regs']} -u {devices['dma']}"
    status = run(TOOL+' status'+flags,'status_before',True)
    assert 'version=0x46584532 (ok)' in status
    assert 'SELFTEST_PASS' in run(TOOL+' selftest'+flags,'selftest',True)
    run('mkdir -p '+REMOTE,'mkdir')
    sftp = c.open_sftp()
    for attempt in report.get('failed_attempts', []):
        target = HERE/(attempt['name']+'_first_attempt_guard.json')
        if not target.exists():
            sftp.get(REMOTE+'/'+attempt['name']+'_guard.json', str(target))
    sftp.put(str(HERE/'guard_capture.py'),REMOTE+'/guard_capture.py')
    if not resume:
        print('IDENTIFY_START (host noise off, reduced +0.03125 probe gain)',flush=True)
        report['identification_gain_q23'] = 262144
        identification = run(TOOL+' identify-record -t 20 -g 262144 -o '+REMOTE+
                             '/fresh_id --ref-gain 0.5 --err-gain 0.5'+flags,'identification',True)
        assert 'ID_RECORD_PASS' in identification
        for suffix in ('shat.hex','left.wav','right.wav','markers.txt'):
            sftp.get(REMOTE+'/fresh_id_'+suffix,str(HERE/('fresh_id_'+suffix)))
    report['identification'] = {side:metrics(read_wav(HERE/('fresh_id_'+side+'.wav'))) for side in ('left','right')}
    assert all(v['clipped']==0 for v in report['identification'].values()), 'ID ADC clipping'
    report['shat_sha256'] = hashlib.sha256((HERE/'fresh_id_shat.hex').read_bytes()).hexdigest()
    print('IDENTIFY_PASS',json.dumps(report['identification']),flush=True)
    save()
    for hz in (0,):
        stimulus = HERE/'host_noise2.wav'
        noise_pattern(stimulus)
        for core, command, coeff, gain, limit in PLAN:
            name = 'noise2_fxlms'
            if any(t['name']==name for t in report['trials']):
                continue
            print('START',name,flush=True)
            player = subprocess.Popen(['paplay','--device='+sink,'--volume=65536',str(stimulus)])
            capture_error = None
            try:
                time.sleep(0.5)
                during=subprocess.check_output(['pactl','get-sink-volume',sink],text=True).strip()
                (HERE/(name+'_volume_during.txt')).write_text(during+'\n')
                assert '75%' in during, 'Host master volume changed during playback'
                prefix = REMOTE+'/'+name
                run(TOOL+' record -n 24000 -B 24 -o '+prefix+'_preflight'+flags,name+'_preflight',True)
                pre = {}
                for side in ('left','right'):
                    dest = HERE/(name+'_preflight_'+side+'.wav')
                    sftp.get(prefix+'_preflight_'+side,str(dest))
                    pre[side] = metrics(read_wav(dest),hz)
                (HERE/(name+'_preflight_metrics.json')).write_text(json.dumps(pre,indent=2)+'\n')
                assert all(x['clipped']==0 and x['injected_band_rms']>0.0003 and x['peak']<0.8 for x in pre.values()), pre
                cmd = TOOL+' '+command+' -t 24 -s '+REMOTE+'/'+coeff+' -o '+prefix+f' -g {gain} -l {limit} --ref-gain 0.5 --err-gain 0.5'+flags
                wrapped = 'python3 '+REMOTE+'/guard_capture.py --uio '+devices['kr260_axil_regs']+' --report '+prefix+'_guard.json --dac-limit '+str(limit*9//10)+' -- '+cmd
                try:
                    output = run(wrapped,name+'_capture',True)
                    assert 'Captured 720000 stereo frames' in output
                except RuntimeError as exc:
                    # A rejected marker contract is a failed capture, not an
                    # attenuation point. Preserve it and finish other trials.
                    if 'physical guard tripped' in str(exc):
                        pass
                    elif 'marker missing, fragmented, or lacks baseline' not in str(exc):
                        raise
                    if 'physical guard tripped' not in str(exc): capture_error = str(exc)
                assert player.poll() is None,'host noise ended early'
            finally:
                if player.poll() is None: player.terminate()
                player.wait(timeout=5)
                player = None
            status = run(TOOL+' status'+flags,name+'_status',True)
            assert all(s in status for s in ('live_faults=0x0','wav_record_ovf=0','capture_drop_count=0'))
            if capture_error:
                sftp.get(prefix+'_guard.json',str(HERE/(name+'_guard.json')))
                guard = json.loads((HERE/(name+'_guard.json')).read_text())
                report['trials'].append(dict(name=name,pattern='noise2',core=core,
                    gain_q23=gain,limiter_q23=limit,preflight=pre,guard=guard,
                    valid_transport=False,valid_anc=False,capture_error=capture_error))
                save()
                print('FAILED_CAPTURE',name,'marker validation',flush=True)
                continue
            for suffix in ('left.wav','right.wav','markers.txt','guard.json'):
                sftp.get(prefix+'_'+suffix,str(HERE/(name+'_'+suffix)))
            marks = dict(line.split('=',1) for line in (HERE/(name+'_markers.txt')).read_text().splitlines())
            assert int(marks['frames'])==720000
            first,last = int(marks['anc_first_frame']),int(marks['anc_last_frame'])
            guard = json.loads((HERE/(name+'_guard.json')).read_text())
            assert 71000<first<74000 and first<last<650000
            assert guard['tripped'] or last>647000
            channels = {side:metrics(read_wav(HERE/(name+'_'+side+'.wav'))) for side in ('left','right')}
            trial = dict(host_volume_during=during,name=name,pattern='noise2',core=core,gain_q23=gain,limiter_q23=limit,
                         preflight=pre,markers=marks,guard=guard,channels=channels,valid_transport=True,
                         valid_anc=not guard['tripped'] and all(v['clipped']==0 for v in channels.values()))
            v=read_wav(HERE/(name+'_right.wav'))
            baseline=metrics(v[first-60000:first-12000],hz)
            tail=metrics(v[last-48000:last],hz)
            trial['error_before']=baseline;trial['error_tail']=tail
            trial['band_reduction_db']=float(20*np.log10(baseline['injected_band_rms']/max(tail['injected_band_rms'],1e-20)))
            trial['rms_reduction_db']=float(20*np.log10(baseline['rms']/max(tail['rms'],1e-20)))
            report['trials'].append(trial)
            save()
            print('DONE',name,'valid_anc='+str(trial['valid_anc']),json.dumps(guard),flush=True)
            assert trial['valid_anc'], 'Guard or clipping: bounded test stopped; inspect saved data'
    report['complete'] = True
    report['protection']='DAC limiter plus external peak/duration guard; FXE2 raw-error guard applies only to engine mode, not FxLMS'
    report['pattern']='300/440/600 Hz tones plus 180-1000 Hz Gaussian noise, saved noise2 pattern'
    sftp.close()
finally:
    if player is not None and player.poll() is None:
        player.terminate(); player.wait(timeout=5)
    if flags is not None:
        # A bounded, separate command restores the known idle/muted state.
        code = 'import mmap,struct,json; f=open('+repr(devices['kr260_axil_regs'])+',"r+b",buffering=0); m=mmap.mmap(f.fileno(),4096); struct.pack_into("<I",m,0x10,0); struct.pack_into("<I",m,0x14,1); print(json.dumps({a:struct.unpack_from("<I",m,a)[0] for a in (8,16,20)}))'
        report['final_controls'] = json.loads(run('python3 -c '+shlex.quote(code),'final_controls',True))
        report['host_sink_after'] = subprocess.check_output(['pactl','get-sink-volume',sink],text=True).strip()
    save()
    c.close()
print('NOISE_TEST_COMPLETE',flush=True)
