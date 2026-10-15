from pathlib import Path
import json,hashlib,numpy as np
P=Path(__file__).resolve().parent
r=json.loads((P/'acoustic/summary.json').read_text());sel=json.loads((P/'selection.json').read_text());candidate=sel['candidate_gain_q23'];base=131072
confirm=[t for t in r['trials'] if t['phase']=='confirm'];assert r['complete'] and len(confirm)==4
stats={str(g):{k:float(np.median([t['matched_reduction_db'][k] for t in confirm if t['gain_q23']==g])) for k in ('injected','low_band','ac_rms','high')} for g in (base,candidate)}
paired=[]
for rep in (1,2):
 a=next(t for t in confirm if t['gain_q23']==candidate and t['repetition']==rep);b=next(t for t in confirm if t['gain_q23']==base and t['repetition']==rep)
 paired.append(a['matched_reduction_db']['injected']-b['matched_reduction_db']['injected'])
benefit=stats[str(candidate)]['injected']-stats[str(base)]['injected']
valid=all(t['valid'] for t in r['trials'])
promote=valid and benefit>=.5 and min(paired)>0 and all(t['matched_reduction_db']['high']>=-1 for t in confirm if t['gain_q23']==candidate)
rec=candidate if promote else base
result=dict(recommended_gain_q23=rec,recommended_gain=rec/8388608,mu=24576,candidate_gain_q23=candidate,promoted=promote,confirmation_medians=stats,candidate_vs_baseline_benefit_db=benefit,paired_benefits_db=paired,criterion=sel['promotion_criterion'],final_controls=r['final_controls'])
(P/'recommendation.json').write_text(json.dumps(result,indent=2)+'\n')
s=f'''# anc-engine TCAR output-gain sweep — 2026-10-15

## Decision

Recommended output gain **+{rec/8388608:g} (`-g {rec}`)** with mu 24576. {'Candidate passed the predefined confirmation criterion.' if promote else 'Retain the baseline: the candidate did not show the required repeatable benefit.'} No FPGA or software defaults were changed.

Candidate gain {candidate} produced {stats[str(candidate)]['injected']:.3f} dB median 180–1000 Hz reduction on the separate validation excerpt; baseline gain 131072 produced {stats[str(base)]['injected']:.3f} dB. Candidate benefit was {benefit:+.3f} dB, with paired benefits {paired[0]:+.3f} / {paired[1]:+.3f} dB.

## Protocol

Screen output gains +0.0078125 / +0.015625 / +0.0234375 / +0.03125 (Q23 65536 / 131072 / 196608 / 262144) with mu fixed at 24576. Each trial has a matched 30-second ANC-off replay and 30-second ANC recording (3 s before, 24 s adaptive, 3 s after). Weights start at zero each run. Primary score is final eight seconds compared against the corresponding OFF window; positive dB means quieter. Early/late within-run scores remain in raw summary for diagnostics but are not used for comparison because TCAR loudness varies.

Reuse the same-day fresh secondary path from ../2026-10-15_tcar_three_core/calibration/error_shat.hex; no later physical setup change was reported. Identification metadata remains DAC +0.03125, error gain 0.5. The tool automatically scales effective SHAT for each live output gain and validates its upload. This verifies configuration, not independent acoustic model accuracy.

Fixed settings: board 192.168.2.226, FXE3; both mic gains 0.5; host analog sink at 75%, stream unity; limiter 65536, external DAC guard 58982, hardware physical-error guard unchanged. No protection limit increases.

Screening audio: TCAR first 45 seconds, mono 24 kHz, 180–1000 Hz filtered, normalized to 6% PCM peak. Confirmation audio: TCAR seconds 45–90 with the same filter and constant scaling (5.214% peak). Compare the selected nonbaseline candidate with baseline twice in reversed order on this separate excerpt. Selection and promotion criteria were saved before confirmation: >=0.5 dB median benefit, positive paired benefit in both repetitions, valid captures and <=1 dB high-frequency growth.

## Measurements

'''+(P/'table.md').read_text()+'''
## Interpretation and limits

This is a bounded gain sweep, not a statistical generalization. Matched playback starts follow the same sequence but are not hardware synchronized. Background and reference-level changes remain possible; reference-band change is shown in the table. The reference-adjusted diagnostic in analysis.json is not independent proof of cancellation because acoustic feedback can affect the reference. TCAR excitation is strongest at lower frequencies; these tests do not establish cancellation of the original unfiltered car spectrum.

Per-trial markers retain requested gain, actual engine mu, SHAT scaling, raw clipping validity, saturation/clamp counts, physical DAC peak and limiter count. Invalid or guard-tripped captures must not be treated as attenuation results. The unchanged limiter and guard constrain how much a gain increase can help.

## Files and reproduction

- acoustic/plan.json and run_gain.py: ordered hardware plan and runner; use a fresh directory or --resume to skip completed trials. Requires host audio and board network access.
- acoustic/tcar.wav and tcar_validation.wav: exact stimuli; calibration/error_shat.hex: exact input model.
- acoustic/*_off_*.wav: matched OFF captures; trial WAVs/markers/guard JSON: recorded evidence.
- analyze.py, select_confirmation.py, report.py: analysis, candidate selection and final report.
- analysis.json, recommendation.json, gain_comparison.png: summarized results.
- validation_provenance.json: separate-excerpt preparation details.

Source: DEMAND, Joachim Thiemann, Nobutaka Ito, Emmanuel Vincent, https://zenodo.org/records/1227121. Audio and adaptations: CC BY-SA 3.0, https://creativecommons.org/licenses/by-sa/3.0/. Full attribution and original download scope: ../2026-10-15_tcar_check/source/ATTRIBUTION.md.

'''
counts={k:sum(int(t['markers'].get(k,0)) for t in r['trials']) for k in ('engine_sat_out','engine_sat_aux','engine_w_clamps','engine_guard_limiter_count','engine_guard_trip')}
s+='## Final status\n\n'+f"{len(r['trials'])} trials; all valid: {valid}. Diagnostic sums: `{counts}`. Final controls (enable, gain, mute): `{r['final_controls'].strip()}`. Host playback stopped. No commit was made.\n"
(P/'README.md').write_text(s)
m={str(f.relative_to(P)):dict(bytes=f.stat().st_size,sha256=hashlib.sha256(f.read_bytes()).hexdigest()) for f in P.rglob('*') if f.is_file() and f.name!='manifest.json' and '__pycache__' not in f.parts}
(P/'manifest.json').write_text(json.dumps(m,indent=2)+'\n');print(json.dumps(result,indent=2))
