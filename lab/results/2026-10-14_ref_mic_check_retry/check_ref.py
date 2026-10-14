"""Host 440 Hz test with ANC muted; correct host master volume to 62 percent."""
import os
for k in ('OPENSSL_CONF','OPENSSL_MODULES','OPENSSL_ENGINES'):
    os.environ.pop(k,None)
import json
import re
import shlex
import subprocess
import time
import wave
from pathlib import Path
import numpy as np
import paramiko
from scipy.io import wavfile
from scipy.signal import welch
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

P=Path(__file__).resolve().parent
REPO=P.parents[2]
pw=re.search(r'`ubuntu`/`([^`]+)`',(REPO/'AGENTS.md').read_text())[1]
host='192.168.2.226'
tool='/home/ubuntu/kr260_axil_dma/engine_test/kr260_anc_tool'
remote='/home/ubuntu/kr260_axil_dma/ref_check_'+time.strftime('%Y%m%d_%H%M%S')
report={'host':host,'remote':remote,'tone_hz':440,'host_peak_fs':0.06,'speaker_volume_changed':True,'requested_host_volume':'62%'}
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
c.connect(host,username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)
def run(cmd,label,root=False):
    i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd) if root else cmd,timeout=25)
    if root:i.write(pw+'\n');i.flush()
    data=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status()
    i.close();o.close();e.close();(P/(label+'.txt')).write_text(data)
    if rc:raise RuntimeError(data)
    return data
def local(args):
    return subprocess.check_output(args,text=True).strip()
def measures(v):
    f,p=welch(v,24000,nperseg=24000)
    tone=float(np.sqrt(p[abs(f-440)<=5].sum()))
    return dict(ac_rms_fs=float(np.std(v)),peak_fs=float(max(abs(v))),
                tone_rms_fs=tone,hum_60hz_rms_fs=float(np.sqrt(p[abs(f-60)<=3].sum())),
                dominant_hz=float(f[np.argmax(p)]),clipped_samples=int(np.count_nonzero(abs(v)>=.9999)))
player=monitor=None
try:
    # The earlier sweep was interrupted. Ensure no host controller is left.
    running=subprocess.run(['pgrep','-af','^/usr/bin/python3 lab/results/2026-10-14_three_core_tone_sweep/run_sweep.py'],capture_output=True,text=True)
    assert running.returncode==1,running.stdout
    assert subprocess.run(['pgrep','-x','paplay'],capture_output=True).returncode==1
    assert not run('pgrep -x kr260_anc_tool || true','board_idle').strip()
    names=run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done','uio')
    devices={s.split(maxsplit=1)[1]:'/dev/'+s.split('/')[4] for s in names.splitlines()}
    flags=' -r '+devices['kr260_axil_regs']+' -u '+devices['dma']
    code='import mmap,struct,json; f=open('+repr(devices['kr260_axil_regs'])+',"r+b",buffering=0); m=mmap.mmap(f.fileno(),4096); struct.pack_into("<I",m,0x10,0); struct.pack_into("<I",m,0x14,1); print(json.dumps({a:struct.unpack_from("<I",m,a)[0] for a in (8,16,20)}))'
    controls=json.loads(run('python3 -c '+shlex.quote(code),'controls_before',True))
    assert controls['8']==0 and controls['16']==0 and controls['20']&1
    run('mkdir '+remote,'mkdir')
    sink=local(['pactl','get-default-sink']);report['sink']=sink
    assert sink=='alsa_output.pci-0000_00_1f.3.analog-stereo'
    report['volume_before']=local(['pactl','get-sink-volume',sink])
    report['mute_before']=local(['pactl','get-sink-mute',sink])
    (P/'sinks_before.txt').write_text(local(['pactl','list','sinks']))
    subprocess.run(['pactl','set-sink-volume',sink,'62%'],check=True)
    subprocess.run(['pactl','set-sink-mute',sink,'0'],check=True)
    print('ANC_MUTED; HOST_VOLUME',local(['pactl','get-sink-volume',sink]),flush=True)
    sftp=c.open_sftp()
    def capture(name,seconds):
        result=run(tool+f' record -n {24000*seconds} -B 24 -o {remote}/{name}'+flags,name+'_capture',True)
        for side in ('left','right'):
            sftp.get(remote+'/'+name+'_'+side,str(P/(name+'_'+side+'.wav')))
        status=run(tool+' status'+flags,name+'_status',True)
        assert 'live_faults=0x0' in status and 'wav_record_ovf=0' in status
        print('CAPTURED',name,flush=True)
    capture('quiet_before',2)
    t=np.arange(20*24000)/24000
    fade=np.minimum(1,np.minimum(t/.05,(t[-1]-t)/.05))
    v=np.rint(32767*.06*fade*np.sin(2*np.pi*440*t)).astype('<i2')
    with wave.open(str(P/'host_440hz.wav'),'wb') as w:
        w.setparams((2,2,24000,0,'NONE','not compressed'))
        w.writeframes(np.repeat(v[:,None],2,axis=1).tobytes())
    with (P/'host_monitor.pcm').open('wb') as mf:
        monitor=subprocess.Popen(['parec','--device='+sink+'.monitor','--raw','--format=s16le','--rate=24000','--channels=2'],stdout=mf)
        player=subprocess.Popen(['paplay','--device='+sink,'--volume=65536',str(P/'host_440hz.wav')])
        print('PLAYING 440 Hz for 20 seconds at 6% PCM peak, host volume 62%',flush=True)
        time.sleep(.7)
        report['volume_during']=local(['pactl','get-sink-volume',sink])
        (P/'sink_inputs_during.txt').write_text(local(['pactl','list','sink-inputs']))
        capture('tone_440hz',4)
        assert player.poll() is None,'Playback stopped early'
        player.wait(timeout=22);player=None
        monitor.terminate();monitor.wait(timeout=5);monitor=None
    time.sleep(.5)
    capture('quiet_after',2)
    report['controls_after']=json.loads(run('python3 -c '+shlex.quote(code),'controls_after',True))
    sftp.close()
    fig,axes=plt.subplots(2,2,figsize=(12,7),constrained_layout=True)
    report['measurements']={}
    for j,side in enumerate(('left','right')):
        report['measurements'][side]={}
        for name in ('quiet_before','tone_440hz','quiet_after'):
            fs,x=wavfile.read(P/(name+'_'+side+'.wav'));assert fs==24000
            x=x.astype(float)/2147483648
            report['measurements'][side][name]=measures(x)
            f,psd=welch(x,fs,nperseg=24000)
            axes[0,j].plot(f,10*np.log10(psd+1e-20),label=name)
            if name=='tone_440hz':axes[1,j].plot(np.arange(2400)/fs,x[24000:26400])
        axes[0,j].set(xlim=(20,1200),xlabel='Frequency (Hz)',ylabel='PSD (dBFS/Hz)',title='Reference (left)' if j==0 else 'Error (right)')
        axes[0,j].axvline(440,color='gray',linestyle='--');axes[0,j].legend()
        axes[1,j].set(xlabel='Time (s), during tone',ylabel='ADC full scale')
    fig.savefig(P/'reference_check.png',dpi=160)
    pcm=np.fromfile(P/'host_monitor.pcm',dtype='<i2')
    pcm=pcm[:len(pcm)//2*2].reshape(-1,2).astype(float)/32768
    if len(pcm)>48000:
        report['host_monitor']=measures(pcm[24000:-12000,0])
    for side,m in report['measurements'].items():
        m['tone_on_vs_before_db']=float(20*np.log10(max(m['tone_440hz']['tone_rms_fs'],1e-15)/max(m['quiet_before']['tone_rms_fs'],1e-15)))
    report['volume_after']=local(['pactl','get-sink-volume',sink])
    print(json.dumps(report,indent=2),flush=True)
finally:
    for process in (player,monitor):
        if process is not None and process.poll() is None:
            process.terminate();process.wait(timeout=5)
    (P/'results.json').write_text(json.dumps(report,indent=2)+'\n')
    c.close()
