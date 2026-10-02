import math,cmath,json,wave,sys,statistics
from pathlib import Path
p=Path(sys.argv[1]);fs=24000;Q=8388608
def read(f):
 with wave.open(str(f),'rb') as w:
  assert w.getsampwidth()==3 and w.getframerate()==fs
  b=w.readframes(w.getnframes())
 return [int.from_bytes(b[i:i+3],'little',signed=True)/Q for i in range(0,len(b),3)]
def tone(v,f,start,dur):
 seg=v[round(start*fs):round((start+dur)*fs)];z=2*sum(x*cmath.exp(-2j*math.pi*f*n/fs) for n,x in enumerate(seg))/len(seg);return z
report={'reference':'left ADC = DAC line reference; right ADC = err_mic','phase_convention':'arg(err/reference); common ADC sample clock, no acoustic onset alignment','probes':[]}
for k in range(1,4):
 left=p/f'probe_{k}_left.wav'
 if not left.exists():continue
 l=read(left);r=read(p/f'probe_{k}_right.wav');row={'run':k,'left_peak':max(map(abs,l)),'right_peak':max(map(abs,r)),'tones':{}}
 for f,start in [(300,1.5),(440,5.5)]:
  a=tone(l,f,start,2);b=tone(r,f,start,2);z=b/a
  windows=[]
  for j in range(8):
   aa=tone(l,f,start+j*.25,.25);bb=tone(r,f,start+j*.25,.25);zz=bb/aa
   windows.append({'gain':abs(zz),'phase_deg':math.degrees(cmath.phase(zz)),'left_amplitude':abs(aa),'left_phase_deg':math.degrees(cmath.phase(aa)),'right_amplitude':abs(bb)})
  row['tones'][str(f)]={'left_amplitude':abs(a),'right_amplitude':abs(b),'err_over_line_gain':abs(z),'phase_deg':math.degrees(cmath.phase(z)),'digital_to_raw_err_gain_estimate':abs(b)/.06,'effective_id_gain_estimate':abs(b)/.06*.9*.5,'windows':windows}
 report['probes'].append(row)
report['repeatability']={}
for f in ['300','440']:
 rows=[v['tones'][f] for v in report['probes']]
 report['repeatability'][f]={'gain_range_db':20*math.log10(max(r['err_over_line_gain'] for r in rows)/min(r['err_over_line_gain'] for r in rows)),'phase_spread_deg':max(abs((a['phase_deg']-b['phase_deg']+180)%360-180) for a in rows for b in rows),'median_gain':statistics.median(r['err_over_line_gain'] for r in rows),'median_phase_deg':statistics.median(r['phase_deg'] for r in rows)}
report['limitations']='Phase is err ADC relative to electrical-reference ADC; absolute digital-command-to-error phase additionally needs reference ADC/converter delay calibration. Playback underflow flags and in-window stability must be checked.'
(p/'synchronized_response.json').write_text(json.dumps(report,indent=2));print(json.dumps({k:v for k,v in report.items() if k!='probes'},indent=2))
for row in report['probes']:
 print('RUN',row['run'],'PEAKS',row['left_peak'],row['right_peak']);print(json.dumps({f:{k:v for k,v in r.items() if k!='windows'} for f,r in row['tones'].items()},indent=2))
