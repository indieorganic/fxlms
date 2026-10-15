from pathlib import Path
import json,hashlib,numpy as np
P=Path(__file__).resolve().parent
r=json.loads((P/'acoustic/summary.json').read_text());selection=json.loads((P/'selection.json').read_text());candidate=selection['candidate_mu']
confirm=[t for t in r['trials'] if t['phase']=='confirm'];assert r['complete'] and len(confirm)==4
assert all(t['valid'] for t in r['trials'])
stats={}
for mu in (24576,candidate):
 ts=[t for t in confirm if t['mu']==mu]
 stats[str(mu)]={k:float(np.median([t['matched_reduction_db'][k] for t in ts])) for k in ('injected','low_band','ac_rms','high')}
 stats[str(mu)]['reference_band_change_db']=float(np.median([t['matched_reference_change_db']['injected'] for t in ts]))
paired=[]
for rep in (1,2):
 a=next(t for t in confirm if t['mu']==candidate and t['repetition']==rep);b=next(t for t in confirm if t['mu']==24576 and t['repetition']==rep)
 paired.append(a['matched_reduction_db']['injected']-b['matched_reduction_db']['injected'])
benefit=stats[str(candidate)]['injected']-stats['24576']['injected']
promote=benefit>=.5 and min(paired)>0 and all(t['matched_reduction_db']['high']>=-1 for t in confirm if t['mu']==candidate)
rec=candidate if promote else 24576
result=dict(recommended_mu=rec,candidate_mu=candidate,promoted=promote,confirmation_medians=stats,candidate_vs_default_band_benefit_db=benefit,paired_benefits_db=paired,criterion=selection['promotion_criterion'],settings=dict(output_gain_q23=131072,limiter_q23=65536,ref_gain=.5,err_gain=.5,engine_id_gain=.03125,engine_id_err_gain=.5),final_controls=r['final_controls'])
(P/'recommendation.json').write_text(json.dumps(result,indent=2)+'\n')
intro=f'''# anc-engine TCAR mu tuning — 2026-10-15

## Decision

Recommended mu: **{rec}**. {'The candidate met the predefined confirmation criterion.' if promote else 'Retain the current default; the candidate did not meet the predefined confirmation criterion.'}

The screening winner was {candidate}. On the held-out excerpt, its median 180–1000 Hz reduction was {stats[str(candidate)]['injected']:.3f} dB versus {stats['24576']['injected']:.3f} dB for default 24576: a difference of {benefit:+.3f} dB. Paired differences were {paired[0]:+.3f} and {paired[1]:+.3f} dB. Only two confirmation trials per setting were run; this is a bounded tuning exercise, not a statistical generalization.

No FPGA or tool-source default was modified. The recommendation applies to this tested setup and source. A fresh tool invocation otherwise continues to use its existing default mu 24576. ANC and playback are stopped.

## Protocol

See `plan.md` and `selection.json`. Five screening runs used mu 24576, 8192, 32767, 4096, 16384 in that order. The strongest eligible non-default candidate was compared against 24576 in two confirmation repetitions with reversed order. Confirmation required >=0.5 dB median benefit across 180–1000 Hz, positive paired benefit in both repetitions, no clipping/guard/transport failure, and no >1 dB high-frequency growth. This criterion was saved before confirmation.

- Board 192.168.2.226, FXE3; register and DMA UIO discovered dynamically.
- Same-day fresh error SHAT reused from `../2026-10-15_tcar_three_core/calibration/error_shat.hex`; no subsequent physical setup change reported.
- Identification metadata: DAC +0.03125, error gain 0.5. Live output gain +0.015625, both input gains 0.5. Effective SHAT scale 0.5.
- Limiter 65536 Q23, external DAC guard 58982, existing hardware raw-error protection unchanged. No gain increase.
- Host analog speaker master 75%, unity stream volume; verified throughout recordings.
- Screening: first 45 s of TCAR, mono 24 kHz, 180–1000 Hz filtered, 6% PCM peak.
- Confirmation: TCAR seconds 45–90, same filter and constant amplitude scale; peak 5.214%, RMS 0.838%. Separate source section was not used to select the candidate.
- Every run starts with zero adaptive weights. Each has its own matched 30-second ANC-off playback and 30-second ANC capture: 3 s before, 24 s adaptive, 3 s after.
- Primary score: final eight seconds of ANC versus the corresponding time window in the matched OFF replay. Positive dB means quieter. Early-OFF/late-ON values are retained as legacy diagnostics, not scored because TCAR loudness changes with time.

## Measurements

'''
text=intro+(P/'table.md').read_text()+'''
## Limits and diagnostics

Reference-band changes are shown to expose source/background differences between paired replays. Subtracting those changes gives a diagnostic reference-adjusted score in analysis.json, but acoustic feedback can itself alter the reference, so that correction is not independent proof of cancellation. Playback and capture are not hardware-trigger synchronized; their identical startup/preflight sequence does not guarantee sample-exact alignment. Ambient periodic noise and weak excitation at higher frequencies remain limiting factors.

Capture validity requires valid markers, no guard trip, no clipping, no host-volume changes and a successful tool exit. Engine mu readback, saturation/clamp/limiter counters and output peaks are preserved in the markers and analysis.json. This experiment tunes mu only; it does not evaluate new adaptation objectives, filter lengths, gains or leakage. A lack of meaningful improvement does not prove mu cannot help under other physical conditions.

## Reproduce and inspect

- `acoustic/run_tuning.py`, `acoustic/plan.json`: complete ordered hardware plan and runner. Fresh directory required; --resume skips completed trials. Network and host-audio access required.
- `calibration/error_shat.hex`: exact measured path used in all runs.
- `acoustic/*_off_*.wav`: matched OFF recordings; `*_left.wav` / `*_right.wav`: ANC recordings; marker/guard files retain validity and diagnostics.
- `prepare_validation.py`, `validation_provenance.json`: held-out audio preparation.
- `select_confirmation.py`: screening selection and saved criterion.
- `analyze.py`, `report.py`: regenerate tables, plot and recommendation with /usr/bin/python3.
- `mu_comparison.png`, `analysis.json`, `recommendation.json`: results.

TCAR source attribution: DEMAND, Joachim Thiemann, Nobutaka Ito, Emmanuel Vincent, https://zenodo.org/records/1227121. Audio and adaptations are CC BY-SA 3.0, https://creativecommons.org/licenses/by-sa/3.0/. Full original-source attribution: ../2026-10-15_tcar_check/source/ATTRIBUTION.md.

No commit was made.
'''
(P/'README.md').write_text(text)
manifest={str(f.relative_to(P)):dict(bytes=f.stat().st_size,sha256=hashlib.sha256(f.read_bytes()).hexdigest()) for f in P.rglob('*') if f.is_file() and f.name!='manifest.json' and '__pycache__' not in f.parts}
(P/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n');print(json.dumps(result,indent=2))
