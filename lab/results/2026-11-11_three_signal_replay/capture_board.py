"""Bounded real closed-loop tone captures with simultaneous DAC command/error."""
import os
for k in ('OPENSSL_CONF','OPENSSL_MODULES','OPENSSL_ENGINES'):os.environ.pop(k,None)
import json,re,shlex,time,subprocess
from pathlib import Path
import paramiko,numpy as np
from scipy.io import wavfile
P=Path(__file__).resolve().parent;ROOT=P.parents[2];pw=re.search(r'`ubuntu`/`([^`]+)`',(ROOT/'AGENTS.md').read_text())[1]
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect('192.168.2.226',username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=15)
D=json.loads((P/'deployment.json').read_text());TOOL=D['tool'];BASE=TOOL.rsplit('/',1)[0];flags=' -r '+D['register_uio']+' -u '+D['dma_uio']+' --ref-gain 0.5 --err-gain 0.5'
sink='alsa_output.pci-0000_00_1f.3.analog-stereo';player=None;report={}
def run(cmd,label):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd),timeout=60);i.write(pw+'\n');i.flush();out=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();(P/(label+'.log')).write_text(out);assert rc==0,(label,out[-1500:]);return out
try:
 s=c.open_sftp();s.put(str(P/'guard_capture.py'),BASE+'/guard_capture.py');s.put(str(P.parent/'2026-11-11_replaced_setup_path_calibration/error_repeat_shat.hex'),BASE+'/calibrated_shat.hex')
 for freq in (500,):
  label='three_signal_'+str(freq);t=np.arange(40*48000)/48000;x=.02*np.sin(2*np.pi*freq*t);x[:4800]*=np.linspace(0,1,4800);wave=P/(label+'_stimulus.wav');wavfile.write(wave,48000,(x*32767).astype(np.int16))
  player=subprocess.Popen(['paplay','--device='+sink,'--volume=65536',str(wave)]);time.sleep(.5);subprocess.run(['pactl','set-sink-volume',sink,'50%'],check=True);time.sleep(.5)
  volume=subprocess.check_output(['pactl','get-sink-volume',sink],text=True);assert '50%' in volume
  cmd=TOOL+' live-record -s '+BASE+'/calibrated_shat.hex -t 6 -g -65536 -l 65536 --trace-three -o '+BASE+'/'+label+flags
  print('CLOSED_LOOP',freq,flush=True)
  run('python3 '+BASE+'/guard_capture.py --uio '+D['register_uio']+' --report '+BASE+'/'+label+'_guard.json --dac-limit 58982 -- '+cmd,label)
  volume_end=subprocess.check_output(['pactl','get-sink-volume',sink],text=True);assert '50%' in volume_end
  player.terminate();player.wait();player=None
  for suffix in ('left.wav','right.wav','dac.wav','trace.bin','markers.txt','markers.bin','guard.json'):s.get(BASE+'/'+label+'_'+suffix,str(P/(label+'_'+suffix)))
  m=dict(l.split('=',1) for l in (P/(label+'_markers.txt')).read_text().splitlines());g=json.loads((P/(label+'_guard.json')).read_text());assert m['capture_valid']=='1' and m['transport_valid']=='1' and m['live_faults']=='0' and not g['tripped'];assert m['capture_layout']=='FXD2_THREE_SIGNAL_REPLAY_V1'
  fs,y=wavfile.read(P/(label+'_right.wav'));peak=float(max(abs(y.astype(float)/2**31)));assert peak<.8
  report[label]={'frequency_hz':freq,'host_volume':volume,'host_volume_end':volume_end,'host_peak':.02,'output_gain_q23':-65536,'raw_error_peak':peak,'guard':g,'markers':m};print(label,'PASS peak',peak,flush=True)
finally:
 if player is not None:player.terminate();player.wait()
 code='import mmap,struct;f=open('+repr(D['register_uio'])+',"r+b",buffering=0);m=mmap.mmap(f.fileno(),4096);struct.pack_into("<I",m,16,0);struct.pack_into("<I",m,20,1)';run('python3 -c '+shlex.quote(code),'closed_loop_mute');(P/'closed_loop_captures.json').write_text(json.dumps(report,indent=2)+'\n');c.close()
