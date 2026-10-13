from pathlib import Path
import wave,json,sys,re
out=Path(sys.argv[1]);stats={}
log=(out/'id_1.log').read_text()
assert 'ID_RECORD_PASS' in log and 'live_faults=0x0 record_overflow=0' in log
for side,name in [('left','ref_mic'),('right','err_mic')]:
 with wave.open(str(out/f'id_1_{side}.wav'),'rb') as w:
  assert (w.getnframes(),w.getframerate(),w.getsampwidth(),w.getnchannels())==(624000,24000,3,1)
  raw=w.readframes(w.getnframes())
 a=[int.from_bytes(raw[i:i+3],'little',signed=True) for i in range(0,len(raw),3)]
 stats[name]={'peak_percent':100*max(abs(x) for x in a)/8388608,'clipped_samples':sum(x<=-8388608 or x>=8388607 for x in a)}
h=[int(x,16) for x in (out/'id_1_shat.hex').read_text().split()]
assert len(h)==750
stats['shat_taps']=len(h);stats['nonzero_taps']=sum(x!=0 for x in h)
stats['id_completed']=int(re.search(r'ID_RECORD_PASS id_completed=(\d+)',log).group(1))
(out/'validation.json').write_text(json.dumps(stats,indent=2)+'\n')
(out/'validate_capture.py').write_text(Path(__file__).read_text())
(out/'README.md').write_text(f'''# Path identification on kria (.138)

Repeated with the drain image, a 20-second internal probe at 50% digital output gain, and 0.5 reference/error input gains. Recorded 3-second baselines before and after the probe. Host output was muted for the procedure and its previous mute state restored afterward.

ID_RECORD_PASS: {stats['id_completed']} identification updates and 624000 recorded frames. See `after.log` for final hardware status and `validation.json` for recording checks.

Raw recording peaks: ref_mic {stats['ref_mic']['peak_percent']:.2f}% FS; err_mic {stats['err_mic']['peak_percent']:.2f}% FS. Clipped samples: reference {stats['ref_mic']['clipped_samples']}, error {stats['err_mic']['clipped_samples']}.

The new path is `id_1_shat.hex` (750 taps, {stats['nonzero_taps']} nonzero). `id_1_left.wav` is ref_mic; `id_1_right.wav` is err_mic. All were retrieved from the board. Successful acquisition and identification completion do not independently establish path-model accuracy or acoustic ANC attenuation.
''')
print(json.dumps(stats,indent=2))
