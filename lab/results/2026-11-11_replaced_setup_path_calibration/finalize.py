"""Persist calibration settings and verify muted final state."""
import os
for k in ('OPENSSL_CONF','OPENSSL_MODULES','OPENSSL_ENGINES'):os.environ.pop(k,None)
from pathlib import Path
import json,re,shlex,subprocess,hashlib,paramiko
P=Path(__file__).resolve().parent;ROOT=P.parents[2];lev=json.loads((P/'levels.json').read_text());ids=json.loads((P/'identification.json').read_text())
assert lev['complete'] and ids['complete']
pw=re.search(r'`ubuntu`/`([^`]+)`',(ROOT/'AGENTS.md').read_text())[1]
settings=dict(board='192.168.2.226',app='kr260_axil_dma_engine3',host_sink=lev['sink'],host_volume_percent=50,reference_input_gain=.5,error_input_gain=.5,identification_output_gain=.015625,identification_output_gain_q23=131072,identification_error_input_gain=.5,limiter_q23=65536,external_dac_guard_q23=58982,anc_output_gain_q23=0,anc_output_muted=True,anc_output_gain_acoustically_validated=False,error_shat='error_repeat_shat.hex',error_shat_sha256=hashlib.sha256((P/'error_repeat_shat.hex').read_bytes()).hexdigest(),feedback_shat='reference_shat.hex',feedback_model_confidence='Provisional: repeat correlation0.803 and relative coefficient difference62.3%; not accepted for precise feedback compensation',note='Raw ADC captures bypass digital input gains. Microphone analog controls were not remotely adjusted. ANC attenuation has not been tested with this setup.')
settings['secondary_repeatability']=json.loads((P/'path_repeatability.json').read_text())['error']
settings['secondary_status']='Repeatable identification candidate; independent physical gain/delay validation pending'
settings['primary_model']='primary_model.mat'
settings['primary_status']='Limited predictability: held-out R2 0.423, SNR2.39dB; do not assume broadband cancellation'
settings['absolute_actuator_delay_calibrated']=False
(P/'settings.json').write_text(json.dumps(settings,indent=2)+'\n')
(P/'calibration.env').write_text('HOST_VOLUME_PERCENT=50\nREF_GAIN=0.5\nERR_GAIN=0.5\nENGINE_ID_GAIN=0.015625\nENGINE_ID_ERR_GAIN=0.5\nIDENTIFICATION_OUTPUT_GAIN_Q23=131072\nLIMITER_Q23=65536\nEXTERNAL_DAC_GUARD_Q23=58982\nANC_OUTPUT_GAIN_Q23=0\nERROR_SHAT=error_repeat_shat.hex\n')
subprocess.run(['pactl','set-sink-volume',lev['sink'],'50%'],check=True)
volume=subprocess.check_output(['pactl','get-sink-volume',lev['sink']],text=True);assert '50%' in volume
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy());c.connect(settings['board'],username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=12)
def run(cmd):
 i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd),timeout=15);i.write(pw+'\n');i.flush();out=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status();i.close();o.close();e.close();assert rc==0,out;return out
try:
 names=run('for f in /sys/class/uio/uio*/name; do echo "$f $(cat "$f")"; done');dev={v.split(maxsplit=1)[1]:'/dev/'+v.split('/')[4] for v in names.splitlines()}
 assert not run('pgrep -x kr260_anc_tool || true').strip()
 code='import mmap,struct,json;f=open('+repr(dev['kr260_axil_regs'])+',"r+b",buffering=0);m=mmap.mmap(f.fileno(),4096);struct.pack_into("<I",m,20,1);struct.pack_into("<I",m,16,0);print(json.dumps({str(a):struct.unpack_from("<I",m,a)[0] for a in (8,16,20,152,156)}))'
 controls=json.loads(run('python3 -c '+shlex.quote(code)));assert controls=={'8':0,'16':0,'20':1,'152':32768,'156':32768},controls
 status=run('/home/ubuntu/kr260_axil_dma/engine3_test/kr260_anc_tool status -r '+dev['kr260_axil_regs']+' -u '+dev['dma'])
 assert 'audio_clk_locked=1' in status and 'live_faults=0x0' in status
 run('chown ubuntu:ubuntu '+shlex.quote(lev['remote']))
 s=c.open_sftp()
 for f in ('settings.json','calibration.env'):s.put(str(P/f),lev['remote']+'/'+f)
 s.close()
 (P/'final_verification.json').write_text(json.dumps(dict(volume=volume,controls=controls,status=status,remote_settings=lev['remote']+'/settings.json'),indent=2)+'\n');print(volume,status,controls)
finally:c.close()
