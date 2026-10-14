"""Deploy final tool and verify both engine commands default to zero DAC gain."""
import os
for key in ('OPENSSL_CONF','OPENSSL_ENGINES','OPENSSL_MODULES'):
    os.environ.pop(key,None)
import hashlib
import json
from pathlib import Path
import re
import shlex
import paramiko
HERE=Path(__file__).resolve().parent
REPO=HERE.parents[2]
info=json.loads((HERE/'deployment.json').read_text())
pw=re.search(r'`ubuntu`/`([^`]+)`',(REPO/'AGENTS.md').read_text())[1]
c=paramiko.SSHClient();c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
c.connect(info['board'],username='ubuntu',password=pw,look_for_keys=False,allow_agent=False,timeout=10)
tool=info['tool']; base=tool.rsplit('/',1)[0]
def run(cmd,label,root=False):
    i,o,e=c.exec_command("sudo -S -p '' bash -c "+shlex.quote(cmd) if root else cmd,timeout=30)
    if root: i.write(pw+'\n');i.flush()
    output=o.read().decode()+e.read().decode();rc=o.channel.recv_exit_status()
    (HERE/(label+'.log')).write_text(output)
    i.close();o.close();e.close()
    if rc: raise RuntimeError(output)
    return output
try:
    with c.open_sftp() as s:
        s.put(str(REPO/'kr260_dma/sw/kr260_anc_tool.c'),base+'/kr260_anc_tool.c')
    run('gcc -O2 -Wall -Wextra -o '+tool+' '+base+'/kr260_anc_tool.c -lm -lpthread','final_tool_compile')
    args=' -r '+info['register_uio']+' -u '+info['dma_uio']+' --ref-gain 0.5 --err-gain 0.5'
    output=run(tool+' engine-live -s '+base+'/test_shat.hex -t 1'+args,'engine_default_live',True)
    assert 'anc-engine output_gain_q23=0' in output
    output=run(tool+' engine-record -s '+base+'/test_shat.hex -t 1 -o '+base+'/default_silent'+args,'engine_default_record',True)
    assert 'Captured 168000 stereo frames' in output
    # Read the documented AXI-Lite gain, output-control and audio-enable registers.
    code='import mmap,struct,json; f=open('+repr(info['register_uio'])+',"r+b",buffering=0); m=mmap.mmap(f.fileno(),4096); print(json.dumps({a:struct.unpack_from("<I",m,a)[0] for a in (0x08,0x10,0x14)}))'
    regs=run('python3 -c '+shlex.quote(code),'final_controls',True)
    control=json.loads(regs)
    assert control['8']==0 and control['16']==0 and control['20']&1
    status=run(tool+' status'+args,'final_status',True)
    assert 'live_faults=0x0' in status and 'wav_record_ovf=0' in status
    result={'tool_source_sha256':hashlib.sha256((REPO/'kr260_dma/sw/kr260_anc_tool.c').read_bytes()).hexdigest(),
            'aarch64_compile':'PASS','engine_live_default_gain':0,'engine_record_default':'PASS','controls':regs.strip()}
    (HERE/'final_tool_validation.json').write_text(json.dumps(result,indent=2)+'\n')
    print('ENGINE_SILENT_DEFAULT_PASS',json.dumps(result))
finally:
    c.close()
