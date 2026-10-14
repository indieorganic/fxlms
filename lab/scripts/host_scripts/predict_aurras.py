"""CLI used by MATLAB: raw off reference/error, SHAT, FIR, calibration JSON."""
import json,sys
from pathlib import Path
from anc_calibration import pcm,read_hex,predict,Q
if len(sys.argv)!=6:raise SystemExit(__doc__)
x,d=map(pcm,sys.argv[1:3]);s=read_hex(sys.argv[3])/Q;q=read_hex(sys.argv[4])
c=json.loads(Path(sys.argv[5]).read_text())
if len(x)!=len(d):raise ValueError('Synchronized captures must have equal length')
print(json.dumps(predict(x,d,s,q,c),indent=2))
