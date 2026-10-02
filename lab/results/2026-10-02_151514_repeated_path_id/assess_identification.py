import json,math,cmath,wave,sys
from pathlib import Path
p=Path(sys.argv[1]);Q=8388608
report={'path':str(p),'runs':[],'background':{}}
for f in sorted(p.glob('shat_*.hex')):
 v=[int(x,16) for x in f.read_text().split()];v=[x-(1<<24) if x&(1<<23) else x for x in v]
 assert len(v)==750
 row={'file':f.name,'clipped_taps':sum(x in (-Q,Q-1) for x in v),'response':{}}
 for hz in [300,440]:
  z=sum(x/Q*cmath.exp(-2j*math.pi*hz*n/24000) for n,x in enumerate(v))
  row['response'][str(hz)]={'gain':abs(z),'phase_deg':math.degrees(cmath.phase(z)),'real':z.real,'imag':z.imag}
 report['runs'].append(row)
for side in ('left','right'):
 with wave.open(str(p/('background_'+side+'.wav')),'rb') as w:
  assert w.getsampwidth()==3;raw=w.readframes(w.getnframes());fs=w.getframerate()
 v=[int.from_bytes(raw[i:i+3],'little',signed=True)/Q for i in range(0,len(raw),3)]
 report['background'][side]={'rms_dbfs':20*math.log10(max(1e-12,math.sqrt(sum(x*x for x in v)/len(v)))),'peak_fraction':max(map(abs,v))}
report['repeatability']={}
for hz in ['300','440']:
 rows=[r['response'][hz] for r in report['runs']]
 spread=max(abs((a['phase_deg']-b['phase_deg']+180)%360-180) for a in rows for b in rows)
 db=20*math.log10(max(r['gain'] for r in rows)/min(r['gain'] for r in rows))
 report['repeatability'][hz]={'max_pairwise_phase_difference_deg':spread,'gain_range_db':db,'passes_provisional_2db_15deg_gate':db<=2 and spread<=15}
report['note']='Repeatability alone does not validate path accuracy or absolute phase. No candidate is promoted automatically.'
(p/'repeatability.json').write_text(json.dumps(report,indent=2));print(json.dumps(report,indent=2))
