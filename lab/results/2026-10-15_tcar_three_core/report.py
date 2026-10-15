from pathlib import Path
import json,hashlib
P=Path(__file__).resolve().parent
r=json.loads((P/'acoustic/summary.json').read_text())
rows=['| Core | Valid | Overall RMS reduction | 180–300 Hz reduction | 180–1000 Hz reduction | 4–12 kHz reduction |','|---|---|---:|---:|---:|---:|']
for t in r['trials']:
 d=t.get('matched_reduction_db',{})
 rows.append('| '+t['core']+' | '+str(t['valid'])+' | '+' | '.join(f'{d[k]:+.2f} dB' if k in d else '—' for k in ('ac_rms','low_band','injected','high'))+' |')
text='''# Three-core TCAR ANC test — 2026-10-15

## Protocol

Fresh calibration after the error mic was changed back, followed by one guarded 24-second ANC interval per core. Each core had its own 30-second ANC-off replay of the identical source and a 30-second ANC capture (3 s before, 24 s ANC, 3 s after). Host playback was restarted from the beginning for each record with the same startup/preflight sequence.

Source: the first 45 s of DEMAND TCAR/ch08.wav, resampled to mono 24 kHz and filtered 180–1000 Hz, normalized to 6% PCM peak with 50 ms fades. This is the **filtered** TCAR version used in the preceding mic setup test. The original unfiltered recording was too weak in the test band. Source WAV is `acoustic/tcar.wav` (legacy runner variable names do not imply synthetic noise).

Host analog speaker master 75%, stream unity; mic input gains 0.5/0.5. Board 192.168.2.226, FXE3. FxLMS output gain −131072 Q23 (−0.015625); engine/Aurras +131072 (+0.015625); limiter 65536; external DAC guard 58982. Engine mu 24576. Built-in engine/Aurras raw-error guards remain active. FxLMS has the external DAC guard; raw error clipping is also checked afterward.

## Fresh calibration

20-second error-path and reference-feedback identify-record measurements both passed with zero transport faults or raw ADC clipping. Identification output gain +0.03125 and input gains 0.5/0.5. Separate 10-second training and validation captures used the retained synthetic calibration noise, not the TCAR evaluation excerpt. Hardware identification completion is not independent proof of path-model accuracy.

The new constrained 750-tap Aurras fit predicted **0.2265 dB** held-out model improvement. It **failed the normal 1 dB performance gate**. Original audits are retained in `calibration/standard_gate/`. For this requested comparison, `experimental_calibration.json` lowered only the predicted-improvement threshold to 0 dB, explicitly marking it experimental. All feedback, coefficient, output RMS, clipping and limiter bounds were retained. This is not a production acceptance or evidence that Aurras improved. Predicted feedback-loop L1 bound was 0.4945 against 0.5; model DAC RMS 0.000133 FS, zero predicted clipping. Physical reference peak stayed within the calibration envelope.

## Matched replay results

Positive reduction means quieter with ANC; negative means louder. Each score compares the last 2 s of the ANC interval against the **same capture-time window in its separate full-length ANC-off replay**. Natural TCAR loudness changes make early-OFF versus late-ON scores misleading; those legacy diagnostics remain in `summary.json` but are not used here.

'''+ '\n'.join(rows)+'''

Playback/capture are not hardware-trigger synchronized. The scripts match start timing and preflight procedure, but small offset differences and changing ambient noise remain. Matching reference-band levels help assess comparability but are not a proof of exact waveform alignment. One trial per core is a screening result, not a statistical ranking. Background noise and weak source excitation above roughly 300 Hz limit broadband interpretation. No claim of cancellation of the entire original car-noise spectrum is made.

## Assessment

All three captures were valid, with no clipped samples, guard trips or transport faults. Anc-engine showed a modest +1.04 dB reduction at 180–300 Hz and +0.74 dB at 180–1000 Hz. FxLMS and Aurras were essentially unchanged. None met the runner's >=1 dB improvement target across 180–1000 Hz. Engine's corresponding reference-band reduction was +0.25 / +0.19 dB, so some measured difference may reflect playback/background variation rather than ANC alone. This run does not establish a reliable algorithm ranking or broad-band acceptance.

## Evidence

- `calibration/`: raw identification, synthetic training/validation, SHAT files, Aurras coefficients and manifest, fit audits, calibration settings and scripts.
- `acoustic/`: three paired OFF/ANC recordings, preflight records, frame markers, protection reports, settings, stimulus and repeat script.
- `comparison.json`: matched scores, reference changes, validity and guard details.
- `tcar_comparison.png`: error RMS over time and final-window spectra.
- `analyze.py`, `report.py`: regenerate analysis/report with `/usr/bin/python3`.

To repeat hardware tests, use a fresh result directory, repeat calibration after any geometry changes, and retain all guard limits. Existing summary files prevent accidental overwrite. The experimental Aurras performance-gate change is a separate JSON file and fitter invocation; `fit_paths.py` alone still uses the standard 1 dB gate.

Source attribution: DEMAND, Joachim Thiemann, Nobutaka Ito, Emmanuel Vincent, https://zenodo.org/records/1227121. Audio and modified excerpts: CC BY-SA 3.0, https://creativecommons.org/licenses/by-sa/3.0/. Original source, download scope and processing provenance: `../2026-10-15_tcar_check/source/ATTRIBUTION.md` and `../2026-10-15_tcar_err_mic_restored/provenance.json`.

'''
text+='## Final state\n\n'+f"Runner complete: {r.get('complete',False)}. Board final controls: {r.get('final_controls','not available').strip()} (enable, output gain, mute). Host playback stopped by runner cleanup. No commit was made.\n"
(P/'README.md').write_text(text)
m={str(f.relative_to(P)):dict(bytes=f.stat().st_size,sha256=hashlib.sha256(f.read_bytes()).hexdigest()) for f in P.rglob('*') if f.is_file() and f.name!='manifest.json' and '__pycache__' not in f.parts}
(P/'manifest.json').write_text(json.dumps(m,indent=2)+'\n')
