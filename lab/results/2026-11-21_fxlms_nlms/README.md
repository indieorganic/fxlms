# FxLMS NLMS (normalized step) on ANC3: 2026-11-21

This implements fix option A from `../2026-11-21_fxlms_adaptation_investigation/`. The
fixed-mu FxLMS update (mu 280, floor dead zone, uniform drift) gets a runtime-selectable
normalized step. It covers RTL, tool, bit-true model, RTL regressions, a separate Vivado
image, board deployment and guarded acoustic trials. **Not committed.**

## Result

Same board, placement, stimulus (`random_noise_stimulus.wav`, seed 20261121, 0.04 FS),
SHAT (`identify_b_shat.hex`, not re-identified), host master 50%, input gains 1.0/0.75,
limiter 65536 and external DAC guard 58982 as the earlier 2026-11-21 runs. FxLMS output
is −131072 Q23. Two repetitions with an ANC-off capture between every trial; rep 2 runs
in reverse order. 180–1000 Hz error-mic band, positive = reduction:

| `--fxlms-nlms-mu` | Rep 1 / Rep 2 (off-adjusted) | Median | Within-trial | Max DAC peak (Q23) | Model prediction |
|---|---:|---:|---:|---:|---:|
| 8389 (0.001) | +2.04 / +1.86 | **+1.95 dB** | +2.28 | 6400 | +2.50 dB, 6275 |
| 25166 (0.003) | +2.85 / +2.94 | **+2.90 dB** | +3.23 | 12033 | +3.42 dB, 10150 |
| 83886 (0.01) | +3.32 / +3.31 | **+3.32 dB** | +3.65 | 21010 | +3.72 dB, 18376 |
| legacy (earlier today, same setup) | −0.55 / −0.57 | −0.56 dB | | ~9800 | |
| reference-only (earlier today) | | +1.93 dB | | | |

- **14/14 captures valid.** All live faults 0, no guard trips (DAC peak at most 21010 of 58982),
  no configuration disabled, volume stable at 50% throughout.
- **Baselines stable:** all 8 ANC-off error-band levels fall within **0.06 dB**
  (0.818–0.823% FS). Bracket drift per trial is at most 0.05 dB. The reference-mic band changed at most
  0.05 dB with ANC on, so the reduction is not a reference-level artifact.
- Repetitions agree within 0.2 dB. Reduction increases monotonically with mu up to 0.01.
  The model predicts mu 0.03 (251658) is unstable (−3 dB, DAC peak about 38500), so it was not run.
- **Board matches the model.** Reported NLMS gains were 18616–19427, 56290–56388 and
  174725–185968 Q19, against model 19250, 57750 and 192500. The DAC peaks agree within about 15%.
  The board is about 0.4–0.6 dB below the open-loop/closed-loop model prediction.
- The raw error-mic peak is about 0.5 FS in **every** capture, including ANC-off. It is the
  same startup transient seen in calibration, below the 0.8 validity limit and not
  caused by ANC.

**Interpretation:** NLMS turns FxLMS from the worst core (−0.5 dB) into the best measured
in this setup. At mu 0.01 it gives +3.3 dB, against +1.9 dB for reference-only and +0.9 dB for
anc-engine earlier today. That is about half of the about 6 dB coherence (Wiener) bound for
this mic placement. This is one stimulus, one session, two repetitions and an error-mic
digital capture. It is a modest broadband reduction, not a general acceptance of
FxLMS tuning. Higher mu than 0.01 is predicted unstable, and anything between 0.01 and 0.03
is untested.

## Step-size sweep 0.01–0.03 (`acoustic_mu_sweep/`)

The protocol is the same as above: same stimulus, SHAT, guards and gains, a 0.01 anchor in the same session,
rep 1 ascending mu, rep 2 descending, and an ANC-off capture between every trial. 18/18 captures valid,
live faults 0, no guard trips, none disabled. 180–1000 Hz error band, off-adjusted:

| mu | Rep 1 / Rep 2 | Median | Max DAC peak | Model (12–24 s) |
|---|---:|---:|---:|---:|
| 83886 (0.010) | +3.21 / +3.48† | **+3.35 dB** | 20844 | +3.72 |
| 125829 (0.015) | +2.96 / +2.89 | **+2.93 dB** | 28752 | +3.35 |
| 167772 (0.020) | +2.47 / +2.50 | **+2.49 dB** | 27008 | +2.66 |
| 209715 (0.025) | +1.53 / +1.68 | **+1.60 dB** | 39964 | +1.35 |
| 251658 (0.030) | not run | | | −3.00 (diverges) |

† `noise_r2_off4`, the baseline after r2's 0.01 trial, was externally disturbed at about 3–15 s.
Both mics rose about 1 dB (error band 0.927% against 0.810–0.816% for the other 9 baselines). That
trial is computed against its clean preceding baseline only
(`r2_mu83886_clean_baseline.json`). With both baselines, `analysis.json` shows +4.08 dB, which is inflated.

**Conclusion:** reduction decreases monotonically above 0.01, as the model predicted (board
within about 0.4 dB of it), and drive rises toward the guard (40k of 59k at 0.025). **mu 0.01
(83886) is the best tested setting**. It reproduces +3.3 dB across two sessions. Lower mu
(0.003–0.01) is the safe operating range. 0.03 was not run because the model predicts it diverges.

## Real-noise WAVs (`acoustic_real_noise*/`)

The four `wave/` recordings were prepared exactly as in `../2026-11-17_anc3_real_noise/` (DC
removed, 48 kHz, tiled to 40 s, 0.1 s fade-in) but at **0.04 FS peak**, the 2026-11-21 calibration
level. That is exactly 2× the 11-17 stimuli. Citypark is very peaky (crest factor 17), so its RMS
is about 11 dB below the others. Each run starts with two fresh 20 s identifications at +131072
and aborts unless the tap correlation is at least 0.99, then runs off → NLMS → off per WAV.
Rep 2 uses the reversed WAV order. Output gain −131072, same guards and limiter as above.

**mu 0.01 (`acoustic_real_noise/`): 3/4 WAVs tripped the external DAC guard (invalid).**
Identification correlation was 0.9970. citypark, airplaneinterior and citynoise tripped at 11.4, 23.3 and 25.1 s
with DAC peaks of 61593, 62193 and 59367 against 58982. All baselines were valid and live faults 0. The
error mic was **still 1–3 dB quieter** in the 180–1000 Hz band right up to each trip, with no
error growth in any band (`diagnose_guard_trips.txt`). So the trips are controller-output peaks on
transients, not observed divergence. They are consistent with NLMS normalization producing
large gains after quiet passages (citypark's gain was 3.9× factoryfan's). The guard was not changed.
Only factoryfan completed (+2.18†/+2.58 dB). `attempt1_missing_sink/` holds a prior
attempt that stopped before any playback (script bug, IDs only).

**mu 0.003 (`acoustic_real_noise_mu25166/`): 24/24 captures valid**, no guard trips, max
DAC peak 13398, live faults 0. Identification correlation 0.9992, and 0.9989 against the morning SHAT.

| WAV | 180–1000 Hz off-adjusted, r1 / r2 | Median | 50–4000 Hz raw median | Note |
|---|---:|---:|---:|---|
| Airplane interior | +3.18 / +3.17 | **+3.18 dB** | +2.37 | clean (drift ≤0.08 dB) |
| Factory fan | +3.00 / +3.62† | **+3.31 dB** | +1.75 | r2 bracket drift 0.83 dB |
| City noise | +0.86 / +1.64 | **+1.25 dB** | +0.95 | clean; r1 ref band +0.69 dB |
| City park | +2.29† / +2.66† | (+2.48) | (+1.77) | **unreliable**: bracket drift 2.8/4.0 dB, ref band −1.7/−2.3 dB |

† bracketing baselines differ by more than 0.5 dB (flagged in `analysis.json`).

**Interpretation:** at mu 0.003, NLMS gives a repeatable **+3.2 dB** on airplane interior and
**+3.0–3.6 dB** on factory fan. City noise gets about +1.3 dB. Citypark's low level leaves its baselines
dominated by background variation, so no value is claimed for it. mu 0.01, the best setting
on the stationary synthetic noise, is **not safe** for these real recordings under the existing
guard. **mu 0.003 is the recommended setting** for mixed material. These results are not
comparable to the 11-17 table (different placement, error gain, stimulus level and image).
A same-session interleaved comparison against reference-only/engine has not been done.

## Same-session three-core comparison on real noise (`acoustic_three_core_real/`)

NLMS FxLMS mu 0.003 (−131072), reference-only (frozen 2026-11-12 `full.hex`, enable
8388607) and anc-engine (+131072, default mu 24576 / objective 0, id gain 0.015625, id err
gain 0.75). All three use one fresh SHAT: identification correlation 0.9994, and 0.9989 against the morning SHAT.
WAVs: airplaneinterior, citynoise, factoryfan at 0.04 FS peak. citypark was excluded because of
baseline drift (see above). Per WAV: off, A, off, B, off, C, off. Core order rotates per
WAV and is reversed in rep 2. **42/42 captures valid**, nothing disabled, no trial flagged
disturbed (all bracket drift ≤0.37 dB), live faults 0, no guard trips. Max DAC peaks: NLMS
11912, reference 8341, engine 3220.

180–1000 Hz error band, off-adjusted, median of 2 repetitions (50–4000 Hz raw in brackets):

| WAV | NLMS mu 0.003 | Reference-only | anc-engine |
|---|---:|---:|---:|
| Airplane interior | **+3.24** (+2.48) | +1.57 (+0.80) | +1.47 (+1.12) |
| City noise | **+1.40** (+0.92) | +1.15 (+0.04) | +0.54 (−0.07) |
| Factory fan | **+3.16** (+2.33) | +0.57 (−0.23) | +1.98 (+1.37) |
| **All trials median** | **+3.03** (+2.21) | +1.15 (+0.04) | +1.47 (+1.12) |

- NLMS is best on all three WAVs in both repetitions. Per-repetition values: airplane 3.25/3.22,
  city 1.16/1.64, factory 2.83/3.48. The margin is clear on airplane interior and factory fan
  (+1.2 to +2.6 dB over the next core). On city noise NLMS and reference-only are close (+1.40 against
  +1.15), so no clear winner there.
- NLMS also gives the largest wide-band (50–4000 Hz) reduction. Reference-only's wide-band effect is
  about 0 dB on every WAV.
- City-noise r1 engine and NLMS trials show about +0.85 dB reference-mic band change (ambient
  variation in the source recording or room). Treat that repetition's city values with caution.
- The three cores' NLMS/airplane/factory values agree with the separate mu-0.003 run above within
  about 0.3 dB.

Limits: one session, two repetitions, three recordings, one mic/speaker placement, error-mic
digital capture. Reference-only was not redesigned for today's placement, and engine runs
at its default mu. This ranks the **tested configurations**, not each core's tuned optimum.

## Design

- **Update (NLMS on):**
  - P = 1 + Σ sat24(xf²>>>23) over the 1050-tap window, updated incrementally per sample
    (add newest, subtract the oldest leaving);
  - g = min(2²³−1, floor((mu·2²³)/max(P,1024)) >> 4), a Q19 gain;
  - w += sat24((g·sat24((e·xf + 2²²)>>>23) + 2¹⁸)>>>19), rounded instead of floored.
  The divider (`nlms_gain_div_q23`, shared with identification) runs in parallel with the
  dot product. Worst case is 3155 cycles per sample against 4166 available at 100 MHz / 24 kHz; legacy uses 3154.
- **Selection:** mu is upload address 1004, the reserved word after the reference header 1003.
  It is written only while the core is idle and cleared by DMA reset, i.e. every tool command's
  `safe_init`. mu 0 or negative (bit 23 set) gives the **original legacy update, bit-exact**.
  It is latched at `start_anc`. It reaches the core only in mode 2 (live), so Phase4 (mode 1) is
  always legacy and bit-exact.
- **Readback:** 850 mu, 851 capability magic `0x4E4C4D` ('NLM'), 852 gain Q19, 853/854 xf
  power low/high.
- **Tool:** `kr260_anc3_tool.c` adds `--fxlms-nlms-mu N` (0..8388607) for `live`/`live-record`.
  **Default 25166 (~0.003)** on images with the 851 magic (made default 2026-11-22);
  `--fxlms-nlms-mu 0` selects the legacy update. On an image without the magic the tool
  uses legacy unless a nonzero mu was given explicitly, which is rejected. It verifies
  readback 850 and prints `fxlms_update`, mu, gain and xf power to stdout and the markers file.
- Files: `kr260_dma/fpga/rtl/{anc_fxlms_24k_bram,fxlms_core_arbiter,kr260_anc3_top}.sv`
  (arbiter parameter `NLMS_ENABLE` defaults to 0; only the ANC3 top sets 1),
  `kr260_dma/sw/kr260_anc3_tool.c`, new `kr260_dma/fpga/tb/tb_fxlms_nlms.sv`.

## Verification

| Step | Evidence | Result |
|---|---|---|
| Bit-true model | `fxlms_model.py` (legacy path re-matches the board-validated FxLMS replay) | reference |
| RTL vs model | `run_rtl.sh` → `rtl_nlms.log`; vectors from `gen_vectors.py` | 7 cases, 12300 samples exact (y, gain, power): quiet lead, mu 0.01, ×40 stress with weight saturation, mu 0, negative mu, Phase4 ignores mu, gain clamp at max mu |
| Regressions | `run_regressions.sh` → `regressions/` (see its README) | Phase4 48000/48000 exact with NLMS_ENABLE 0 and 1; live drain; SHAT persistence; FXE3 shared top; ANC3 reference and modes: **all pass** |
| Closed-loop prediction | `closed_loop_sim.py` → `closed_loop_mu*.json` | recorded-signal model, mu 0 … 0.03 |
| Vivado 2024.2 | `build/` (isolated scratch root, working-tree RTL) | setup **1.080 ns**, hold **0.010 ns**; core inventory exactly one FxLMS, engine and reference core |
| Board deploy | `board/deploy_board.py`, `deployment.json` | ANC3 version, aarch64 compile `-Wall -Wextra -Werror`, selftest, clock-check, 513-frame record, installed hash |
| Board silent | `board/validate_board.py`, `validation.json` | Phase4 48000/48000 exact before and after an NLMS run; mu 0 → legacy; mu 83886 → NLMS, gain matches formula; out-of-range mu rejected; faults 0 |
| Default mu | `board_default_mu/validate_default_mu.py`, `validation.json` | On-board rebuild; option omitted → NLMS 25166 (gain 2268219); explicit 0 → legacy; faults/overflow 0; Phase4 48000/48000 exact afterwards (silent, -g 0) |
| Acoustic | `acoustic/run_test.py`, `analyze.py` → `analysis.json`, `summary.csv`, `comparison.png`, `baselines_spectra.png` | table above |

**Pre-existing testbench issue found:** the tracked `tb_phase4_integration.sv` hangs on the
committed RTL. It enables Phase4 during the reset clear, and since the 2026-10-05 drain fix the
arbiter drops that start. The regression uses a patched copy; details are in `regressions/README.md`.
The tracked bench and board are unaffected. The bench could be fixed in-tree if wanted.

## Image and deployment

- Bundle `kr260_dma/fpga/app_anc3_nlms/` (filename `kr260_axil_dma_top.bit.bin` kept for
  the dtbo), XSA `kr260_dma/fpga/kr260_anc3_nlms_top.xsa`, `manifest.json`.
- Bitstream SHA-256 `72c30491c98a548c4cffa8013ee8a73ef2b89f32b8137ea0a94354df0ec7eea6`.
- **The version register is unchanged (`0x414e4333`)**. Distinguish by hash or readback 851.
- The baseline `app_anc3` bundle and `kr260_anc3_top.xsa` are byte-identical to before
  (`build/baseline_untouched_before.sha256`).
- Board 192.168.2.226 now has **`kr260_anc3_nlms`** loaded (registers `/dev/uio5`, DMA
  `/dev/uio4`). Tool: `/home/ubuntu/kr260_anc3_nlms/test/kr260_anc_tool`. `kr260_anc3` and
  all other apps remain installed. Boot defaults are unchanged. Roll back with
  `xmutil unloadapp; xmutil loadapp kr260_anc3`.
- Final state (after the 2026-11-22 default-mu check): output gain 0, mute 1, CW_MODE 2,
  input gains 1.0/1.0 (left by the final Phase4). Host playback is stopped.
  Reapply error gain 0.75 before acoustic tests.

## Next steps (not done)

- (Done: see the step-size sweep above; 0.01 is best on stationary synthetic noise.)
- (Done: real-noise WAVs; mu 0.003 recommended, mu 0.01 trips the guard on transients.)
- (Done: same-session three-core comparison; NLMS mu 0.003 best on all three WAVs.)
- Re-tune reference-only and engine for the current placement before a final ranking.
- Optional RTL refinement for transient robustness: a larger NLMS power floor (currently
  1024) or a per-sample gain cap, so mu can be higher without output peaks.
- (Done 2026-11-22: NLMS mu 0.003 is the tool default; AGENTS.md and the project doc updated.)
- The legacy-image fallback (default with `kr260_anc3`, no NLMS) is code-reviewed but was
  not exercised on hardware, since that would require switching the app.
