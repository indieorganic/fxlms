# AGENTS.md

Orientation for an agent picking up this repo cold. This project has two
layers, built in this order:

1. **Core FxLMS IP** (repo root: `rtl/`, `tb/`, `sim/`, `matlab/`) -- a
   fixed-point (Q1.23) FxLMS active-noise-cancellation algorithm core,
   developed and verified in MATLAB then ported to SystemVerilog through
   "Phases 1-5" (digital platform -> DMA transport -> deterministic
   replay -> digital closed loop -> full-duplex live I2S). Background:
   `docs/fxlms_development_flow.md`.
2. **KR260 board port** (`kr260_dma/`) -- puts that core (plus a separate
   WAV record/playback path) on a real Kria KR260 FPGA board with real
   I2S audio hardware. **This is where almost all current work happens.**
   Full history/rationale: `docs/kr260_axil_live_anc_port.md` (long,
   numbered sections -- read the latest few sections first, they're
   appended chronologically and record the most recent bugs/fixes).

## Start here: ANC3 handoff (updated 2026-11-22)

**The current development target is ANC3**, a separate persistent Vivado project
with exactly three ANC controllers: reference-only FIR, FxLMS and anc-engine.
The older designs and deployment notes below are historical context. Do not
choose FXE3/Aurras or the original combined project merely because a later
historical paragraph calls it "current". Hardware state below was last verified
on **2026-11-17**, not on this document's update date; rediscover it before use.

### Project, build and source entry points

- Vivado **2024.2** project:
  `/data/fxlms/kr260_dma/fpga/kr260_anc3/kr260_anc3.xpr`.
- Top: `kr260_dma/fpga/rtl/kr260_anc3_top.sv`, module `kr260_anc3_top`.
- Matching tool source: `kr260_dma/sw/kr260_anc3_tool.c`. It checks ANC3 before
  register writes and rejects Aurras commands before opening hardware devices.
- Build: `kr260_dma/fpga/build_anc3.tcl`; package:
  `kr260_dma/fpga/package_anc3.py`. `create_anc3_project.py` creates the project
  only if absent; normally open/build the existing project. See
  `docs/kr260_anc3_project.md` for exact commands and interfaces.
- Bundle: `kr260_dma/fpga/app_anc3/`; XSA:
  `kr260_dma/fpga/kr260_anc3_top.xsa`.
  The bundle deliberately retains `kr260_axil_dma_top.bit.bin` because that
  filename is embedded in its device-tree overlay. Do not rename it alone.
- Build commit: **`a7a662e`** (`Add separate ANC3 Vivado project with three ANC cores`).
- Version: **`0x414e4333` (ANC3)**. Bitstream SHA-256:
  `4c0f5c878493ce085f76c46df6ffdc7f9413c6b2a1fafe42c1649f6e11a4e792`.
- Vivado setup/hold slack: **1.283/0.010 ns**. Synthesis checks exactly one
  instance each of `anc_fxlms_24k_bram`, `anc_engine_core` and
  `reference_only_fir_core`, and no Aurras instance.

| Controller | CW_MODE | Coefficient bank |
|---|---:|---:|
| FxLMS | 2 | 0 |
| anc-engine | 6 | 2 |
| Reference-only FIR | 7 | 3 |

Mode **5 is reserved and muted**, and bank 1 reads zero. WAV/DMA and Phase4
remain available. Three-signal synchronized replay supports FxLMS and
reference-only; engine uses its existing capture/diagnostic interface.
Reference-only is a frozen **256-tap Q29 FIR** with a typed manifest. Its
output gain word is an enable: **0** silent or **8388607** enabled, not an
additional amplitude multiplier. Error mic data is analysis-only for this core.
Engine retains objective 0 and default mu 24576 Q15. Do not weaken guards.

### Last verified board state and validation

- Board: **192.168.2.226**, SSH `ubuntu` using the credentials/procedure in
  the Hardware/RUNBOOK sections below (Paramiko password authentication).
- Loaded app: **`kr260_anc3`**. On-board matching tool:
  `/home/ubuntu/kr260_anc3/test/kr260_anc_tool`.
- Last UIO mapping: registers `/dev/uio5`, DMA `/dev/uio4`. Discover names
  under `/sys/class/uio/` after every reload; never assume numbering persists.
- Final state: mode 0, output gain 0, mute 1, input gains reference 1.0/error
  0.5; host playback stopped, host master 50%. Check these again before testing.
- Previous active app was `kr260_axil_dma_drain`. Its bundle and other apps
  remain available; boot defaults were not changed.

Evidence: `lab/results/2026-11-17_anc3_project/` (build/RTL),
`lab/results/2026-11-17_anc3_board/` (deployment and hardware).
The package manifest records predeployment status; the board directory's
`deployment.json` records the subsequent successful deployment.

Passed aarch64 compile with `-Wall -Wextra -Werror`, installed image hash/version,
selftest, clock check and 513-frame DDR recording. Phase4 matched all 48,000
output/error samples exactly (14.17 dB **digital** attenuation). Muted captures
passed for all three cores, including 720,000-frame/30-second reference and
engine captures. Reference integer replay matched **600,012 transactions**;
FxLMS replay matched **24,004**, with zero mismatches. At zero output gain,
engine effective SHAT is zero, so its muted validation proves transport and
execution, not nonzero adaptive convergence. Digital checks do not establish
acoustic cancellation.

Focused RTL regression: `bash kr260_dma/fpga/sim/run_anc3.sh`. It checks reference
output, coefficient readback, mute/protection, controller handover, reserved
mode/bank behavior and engine guard retention. Board reproduction scripts are
`deploy_board.py` and `validate_board.py` in the board evidence directory;
**deployment switches the app**, so read them before executing. Prefer read-only
status/version checks first, following `lab/guides/RUNBOOK.md`.

### Latest acoustic comparison and interpretation

Read `lab/results/2026-11-17_anc3_real_noise/README.md` and `analysis.json` before
making performance claims. Four real WAVs from `wave/` were tested twice with
rotating core order: airplaneinterior, citynoise, citypark and factoryfan.
The remaining synthetic WAV was excluded. **32/32 captures were valid**, without
clipping, guard trips or transport faults. Each capture was 3 seconds off,
24 seconds on, 3 seconds off; analysis used seconds 5–26.

Settings: host master 50% (verified after opening playback and throughout each
run), stimulus mono peak 0.02 FS, reference/error gains 1.0/0.5, limiter 65536,
external DAC guard 58982 Q23. FxLMS output was **-131072** Q23 and engine
**+131072** Q23; signs follow their existing update conventions. Reference-only
used its existing frozen full FIR, output enable 8388607 and ramp step 64.
These are tested configurations, not universally accepted tuning defaults.

Two fresh 20-second secondary-path IDs at +131072 Q23 had tap correlation
0.998221 and 6.02% relative L2 difference. Both adaptive cores used
`identify_b_shat.hex`; engine ID gain/error gain were 0.015625/0.5. Reference-only
was not redesigned for these recordings. Preserve the gain/path provenance.

Median **off-window-adjusted 180–1000 Hz estimates**, positive means reduction:

| Recording | Ref-only | FxLMS | anc-engine |
|---|---:|---:|---:|
| Airplane interior | 1.42 dB | 1.22 dB | 1.45 dB |
| City noise | 1.50 dB | 2.24 dB | 0.75 dB |
| City park | 0.52 dB | 0.01 dB | 0.20 dB |
| Factory fan | 0.55 dB | 0.38 dB | 0.85 dB |

**No clear overall winner or reliable strong broadband cancellation is
established.** ANC-off levels drifted by several dB; exact waveform alignment
passed for only 12/24 active trials. Off-window correction removes only a
constant level shift, not within-run nonstationarity. FxLMS city-noise adjusted
results ranged from +5.19 to -0.70 dB. Reference-only was more repeatable, but
benefits were modest. Raw paired results, both repetitions, validity markers,
volume checks and plots are retained. Do not present this table as precise
accepted attenuation or the large first-run raw differences as algorithm gains.

### FxLMS NLMS image and default (2026-11-21/22)

- Separate app **`kr260_anc3_nlms`** (bundle `kr260_dma/fpga/app_anc3_nlms/`, XSA
  `kr260_dma/fpga/kr260_anc3_nlms_top.xsa`, bitstream SHA-256
  `72c30491c98a548c4cffa8013ee8a73ef2b89f32b8137ea0a94354df0ec7eea6`, setup/hold
  1.080/0.010 ns) adds a normalized FxLMS update in mode 2 only. Version stays
  `0x414e4333`; distinguish it by hash or by readback 851 = `0x4E4C4D`. mu is upload
  address 1004 and is cleared by every DMA reset, so the tool writes it each run.
  mu 0 is bit-exact legacy; Phase4 is always legacy and stays 48000/48000 exact.
- **Tool default `--fxlms-nlms-mu` is 25166 (~0.003)** on NLMS-capable images. Use
  `--fxlms-nlms-mu 0` for the legacy update. On the plain `kr260_anc3` image the tool
  falls back to legacy unless a nonzero mu is given explicitly (then it errors).
  Live FxLMS gain must be **negative** (−131072) when SHAT was identified at +131072.
- Why 0.003: mu 0.01 was best on stationary synthetic noise (+3.35 dB) but tripped
  the external DAC guard on 3 of 4 real WAVs. At 0.003, 24/24 real-noise captures
  were valid. A same-session interleaved comparison (42/42 valid) gave
  180–1000 Hz medians of NLMS +3.03, reference-only +1.15, engine +1.47 dB; NLMS was
  best on airplane, city noise and factory fan, and close to reference-only on city
  noise. Reference-only and engine were not retuned, so this ranks tested configs only.
- Board 192.168.2.226 has `kr260_anc3_nlms` loaded (regs `/dev/uio5`, DMA `/dev/uio4`
  on 2026-11-22), tool `/home/ubuntu/kr260_anc3_nlms/test/kr260_anc_tool`; left muted,
  output gain 0. Roll back with `xmutil unloadapp; xmutil loadapp kr260_anc3`.
- Evidence, scripts and caveats: `lab/results/2026-11-21_fxlms_nlms/README.md`.
  The tracked `tb_phase4_integration.sv` hangs since the drain fix (pre-existing);
  see that directory's `regressions/README.md`.

### Algorithm work, next steps and workspace preservation

- `fb83eb5` implemented the constrained reference-only improvement workflow.
  Read `lab/results/2026-11-17_reference_only_improvement/README.md`,
  `matlab/design_reference_only_fir_improved.m` and
  `lab/results/2026-11-17_reference_only_paths/`. **None of 12 candidates passed
  the predeclared selection gates**; the frozen baseline remains. Do not load
  a diagnostic candidate as an accepted improvement or retune on selection data
  and then call it independent validation.
- Recommended next measurement: establish stable ANC-off levels and adequate
  source-to-background ratio before further algorithm ranking. Preserve guards,
  verify levels after opening playback, and use repeated/interleaved baselines.
  Recalibrate when mic/speaker placement or gains change. Investigate drift
  before treating corrected fractions of a dB as improvements.
- The 2026-11-17 and 2026-11-21 result directories under `lab/results/` are
  committed (2026-11-22). As with other evidence, `*.log` and `*.bin` (marker)
  files are excluded by `.gitignore` and exist only in the local working tree.
  Preserve them; they are not disposable generated caches. Commit only when the user asks.
- Seven unused synthetic WAV variants under `wave/` were removed on 2026-11-22.
  `synthetic_noise_mono_24khz_24bit.wav` and the real-noise WAVs remain. The original
  ZU15MINI (xczu15eg) platform was removed on 2026-11-22: the top-level `fpga/`
  Vivado/PetaLinux projects, the `fpga/*.bit` and `bitfile/` bitstreams, and the
  root `BOOT.BIN`/`boot.scr`/`image.ub`. Tracked parts remain in history at
  `7f8e812`; the untracked builds and bitstreams are gone. The root core IP
  (`rtl/`, `tb/`, `sim/`, `sw/`) and the board PDFs are kept, and older docs
  still mention `fpga/audio_dma` as history. The untracked Oct-23 result directories were deleted at the user's
  request on 2026-11-22; the committed Oct-23 directories remain. Also removed
  on 2026-11-22 (in history at `5fff5bf`): the 2026-10-14 `ref_mic_check*`
  microphone-troubleshooting runs, the cancelled `2026-10-14_three_core_tone_sweep`,
  the two guard-tripped `2026-10-14_fxlms_noise_*` runs and the 2026-10-15
  `err_mic_replacement_check` / `host_noise_mic_check` / `host_noise_mono_check`
  setup checks, and the 2026-10-15 `tcar_engine_gain` / `tcar_engine_tuning`
  engine sweeps. Those sweeps kept the engine defaults (gain +0.015625, mu 24576). Always inspect
  `git status` first; this snapshot can change with other sessions.
- Use `/usr/bin/python3` for NumPy/SciPy/Paramiko scripts; the default Python may
  be the PetaLinux SDK interpreter without dependencies. Clear SDK
  `LD_LIBRARY_PATH` and incompatible `OPENSSL_*` overrides for board scripts.
  MATLAB is `/home/harry/bin/matlab`. Never bypass transport/guard validity checks
  or treat a failed record as a valid attenuation result.

## Historical platform state (2026-09 onward)

The following sections record earlier milestones. Their "current", "loaded"
and "deployed" labels describe those dates; the ANC3 handoff above takes
precedence for new work.


The original KR260 FPGA designs under `kr260_dma/fpga/`, in build order:

| Design | Bitstream dir | Tool | Status |
|---|---|---|---|
| `kr260_fxlms` | `app_fxlms/` | `kr260_fxlms_tool.c` | Superseded/historical -- an early live-ANC-only port with an open status-readback bug (`docs/kr260_fxlms_live_anc_port.md`). Not the current target. |
| `kr260_axil` | `app_axil/` | `kr260_axil_tool.c` | Standalone live ANC + Phase4 regression (no DMA). Still valid and deployed. |
| `kr260_audio` | `app_audio/` | `kr260_audio_tool.c` | Standalone WAV record/playback via `axi_dma`. Still valid and deployed. |
| **`kr260_axil_dma`** | `app_axil_dma/` | `kr260_anc_tool.c` | **Original combined platform**: merges `kr260_axil` + `kr260_audio` into one bitstream, mode-switched via the `CW_MODE` register (`MODE=2` live ANC/loopback default, `MODE=1` Phase4, `MODE=4` WAV). One shared Pmod I2S2 front end. Design writeup: `docs/kr260_axil_live_anc_port.md` §11; architecture/build flow: `docs/kr260_axil_dma_design_report.md`. |

`kr260_anc_tool.c` is a superset of `kr260_axil_tool.c` (same live/
loopback/identify/phase4 commands, same flags) plus `kr260_audio_tool.c`'s
WAV commands (`play`, `record`, `wav-loopback`). New three-core work now uses
`kr260_anc3`/`kr260_anc3_tool.c` as described above. The legacy combined and
standalone tools still need mirrored fixes when the bug is shared (see below).
The combined design also has `live-record`: it captures both raw ADC
channels into DDR while live ANC runs, with ANC-on frame markers and a
30-second total capture limit. Lab procedure:
`lab/guides/ONE_BOARD_LIVE_CAPTURE_TEST_PLAN.md`.

**Current shared-controller candidate, FXE3 (2026-10-14):** Loaded as
`kr260_axil_dma_engine3` on **192.168.2.226**, tool
`~/kr260_axil_dma/engine3_test/kr260_anc_tool` (currently registers `/dev/uio5`,
DMA `/dev/uio4`; rediscover after reload). FXE3 (`0x46584533`) adds shared
Aurras/engine raw-error protection, simultaneous trip reasons, actual alternative
coefficient-bank readback, typed Aurras manifests, diagnostic capture preservation,
and optional output snapshots. It retains the FXE2 engine objective by default;
two alternative objectives remain simulation parameters, not promoted defaults.
Aurras commands default silent and require `--coef-manifest`; explicit signed
Q1.23 gains must be in −8388608..8388607. Positive unity must never be encoded
as 8388608. The same gain-range/default correction is mirrored in the standalone
AXI-Lite tool. Failed records retain completed samples plus per-frame markers,
with explicit validity and exit status; never analyze them as accepted attenuation.
`--trace-output` replaces both raw mic channels with held controller/DAC snapshots;
check `capture_layout` before analysis. `identify-record --id-reference` measures
the speaker-to-reference path; the raw WAV channel order is unchanged.

Bundle: `kr260_dma/fpga/app_axil_dma_engine3/`; matching XSA:
`kr260_dma/fpga/kr260_axil_dma_engine3_top.xsa`. Binary SHA-256:
`ee7b38cb54c322aff4e1156fd73ef4ef3b3e4e325c66832461120d9c26c771ab`.
Build with `build_axil_dma_record.tcl`, package with `package_engine3.py`; keep
FXE2 and earlier bundles intact. The candidate bitstream is intentionally retained
with its deployment manifest. Timing: setup 1.351 ns, hold 0.012 ns. Unit tests,
combined-top ownership/guard/readback tests, Q24 C/RTL objective comparisons,
aarch64 tool builds, bit-exact 48,000-frame Phase4, three-core silent captures,
720,000-frame capture and deliberate invalid-marker preservation passed.
Operational contract, current MATLAB/Python workflow and experimental limits:
`docs/shared_anc_fxe3.md`. Evidence: `lab/results/2026-10-14_shared_anc/`.
The final acoustic status is in that directory's README; do not infer acoustic
acceptance from these implementation and transport checks. After the microphone
repair, both inputs again detected host noise without clipping. Host volume can
change when streams open: apply 75% after opening playback and verify it during
recording, not only before launching `paplay`.

The completed comparison has 18 valid runs (three repetitions per core/stimulus),
with no clipping, guard trips or transport faults. Median reductions for engine
versus calibrated Aurras: 200 Hz 29.28/1.31 dB; 500 Hz 32.04/−2.28 dB;
mixed-noise total RMS 6.19/1.64 dB. Neither demonstrated reliable broadband
non-tone reduction. Aurras remains experimental because 500 Hz grew. Engine's
deployed adaptation objective is unchanged; fresh calibration and microphone
setup prevent attributing differences from earlier sessions to algorithm changes.
ANC and host playback were stopped after testing.

The subsequent matched FxLMS repeat is saved under
`lab/results/2026-10-14_fxlms_fxe3_comparison/`: three repetitions each, all nine
valid, using the same WAVs and error SHAT, input gains 0.5/0.5, native FxLMS
output gain −0.015625 and limiter 65536. Median reductions: 200 Hz 35.79 dB,
500 Hz 22.98 dB, mixed-noise total RMS 4.60 dB. The mixed-noise non-tone band
grew 0.97 dB; no broadband benefit is established. This was a later session,
not an interleaved three-core comparison. FxLMS uses the external DAC guard;
the shared raw-error hardware guard applies only to Aurras/engine. Playback
and ANC were stopped afterward.

The subsequent rotating-order three-core synthetic-noise repeat is under
`lab/results/2026-10-14_three_core_noise_repeat/`. All nine runs were valid
(three per core), reusing the same calibration and noise2 WAV. Median total
RMS reductions: FxLMS 4.69 dB, engine 5.72 dB, Aurras 1.81 dB. Non-tone
180–1000 Hz levels grew by 0.77/0.80/0.60 dB respectively; the benefit remains
tonal. Gains and limiter match the preceding tests. ANC and playback are stopped.

**Objective-1 experiment (2026-10-15):** Separate bundle/app
`app_axil_dma_engine3_obj1` / `kr260_axil_dma_engine3_obj1`, matching XSA
`kr260_axil_dma_engine3_obj1_top.xsa`, tool `~/kr260_axil_dma/engine3_obj1_test/kr260_anc_tool`.
Bitstream SHA-256 `6a16b60b87e395b654338abcce159fabf7f1fb7f9808d4c64876a9e74355f215`.
Same FXE3 version register; distinguish by app name and verified hash.
Top parameter `ENGINE_UPDATE_OBJECTIVE` defaults to 0; build script accepts
isolated root and objective as two arguments. Objective-1 C/RTL, combined-top,
guard, timing, board Phase4 and silent captures passed. Its first TCAR trial
at mu 24576, +0.015625 output tripped the external DAC guard after about
0.44 seconds of ANC; capture is invalid and no attenuation is accepted.
Objective 0 was restored; retain objective 1 only as an experimental image.
Follow-up small-mu TCAR trials: mu 256/512 completed cleanly with 0.698/0.605 dB
matched 180–1000 Hz reduction; mu 1024 tripped the external DAC guard after
about 15.4 s of ANC, so 2048 was skipped and objective 0 restored again.
Evidence: `lab/results/2026-10-15_objective1_small_mu/`. The failed 1024 run
has board capture_valid=1 but external guard tripped=true; use both validity
sources. Small-mu results are single trials, not a production recommendation.
Details: `docs/anc_engine_objective1.md`; evidence and rollback script:
`lab/results/2026-10-15_engine_objective1/`. Do not relax guards or treat
successful digital verification as acoustic acceptance.

**Retained anc-engine baseline, FXE2 (2026-10-14):** The separate app
`kr260_axil_dma_engine2` remains available on **192.168.2.226**, with tool
`~/kr260_axil_dma/engine2_test/kr260_anc_tool` (`-r /dev/uio5 -u /dev/uio4`,
rediscover after reload). It uses Q24 weights, runtime mu, gain/polarity-aware
SHAT loading/readback, and independent raw-error growth/peak/high-frequency
protection with a latched DAC mute. Modes remain FxLMS=2, Aurras=5, engine=6.
Engine commands now require FXE2 plus `--engine-id-gain` and
`--engine-id-err-gain`; defaults remain silent (`-g 0`). Use the old tool with
the retained FXE1 app. Full interface, examples and limits:
`docs/anc_engine_fxe2.md`. Evidence: `lab/results/2026-10-14_anc_engine2/`.
Bundle: `kr260_dma/fpga/app_axil_dma_engine2/`; XSA:
`kr260_dma/fpga/kr260_axil_dma_engine2_top.xsa`. Bitstream SHA-256:
`7fa9cb52bebb7cd50a44423271d001799deb0cd2ffc4fd75ca52fb3d15f52711`.
Vivado timing passed (setup 1.687 ns, hold 0.011 ns); full unit suite,
recorded-input C/RTL replay, on-device compile, bit-exact Phase4, silent
three-core captures and 30-second engine capture passed. The first candidate
failed Phase4 because a coefficient-address filter was accidentally placed
on the register-block output; the corrected image above passed. The build
script now writes the engine2 XSA; copy its implementation `.bin` into the
separate engine2 bundle and verify hashes. Do not overwrite the FXE1 bundle.
Corrected-volume bounded trials at verified 75% host master achieved **32.32 dB
at 200 Hz and 25.29 dB at 500 Hz** tone reduction (total error RMS reductions
11.29/1.98 dB), without clipping, guard trips or transport faults. Tone levels
recovered within 0.04 dB when ANC stopped. Evidence and repeat scripts:
`lab/results/2026-10-14_anc_engine2_75pct/`. Recorded-input C replay matched all
final core/update/weight diagnostics exactly. Earlier FXE2 acoustic trials had
host master raw 62/65536 (displayed 0%) and are invalid for acoustic comparison;
these are retained in the parent FXE2 evidence directory. Explicitly check
`pactl get-sink-volume`: raw 62 is not 62%. Do not generalize these two-tone
results to broadband. Board/host playback are off; host master remains 75%.
A subsequent 24-second mixed-noise trial (300/440/600 Hz plus 180–1000 Hz
noise) reduced total error RMS by 2.59 dB and injected-band energy by 3.63 dB.
Tone reductions were 10.23/6.20/−0.14 dB; noise excluding those tones changed
only 0.23 dB, so this is not a broadband cancellation pass. No clipping,
guard trips or transport faults occurred. Evidence and plots:
`lab/results/2026-10-14_anc_engine2_noise/`. Board/host playback remain off.
The subsequent same-pattern FxLMS comparison hit the external DAC guard at
−0.25 gain, then again at −0.015625 (matching anc-engine's gain magnitude).
Observed DAC peaks were 62577/65536 Q23 against a 58982 guard and 65536
limiter. Both captures failed marker validation and saved no ANC WAVs, so no
FxLMS attenuation result is available. The matched-gain reference peak reached
scaled full-scale. A transient preflight DMA failure recovered on retry.
Evidence: `lab/results/2026-10-14_fxlms_noise_comparison/` and
`lab/results/2026-10-14_fxlms_noise_matched_gain/` were removed from the working
tree on 2026-11-22. Retrieve them with `git show 5fff5bf:<path>`. The raw-error hardware
guard is engine-only; FxLMS used the external DAC guard. Playback/ANC are off.

**Previous third-core image, anc-engine (2026-10-14):** The previous combined image is **FXE1**
(`0x46584531`), adding `CW_MODE=6` beside FxLMS (2) and Aurras (5). It ports
anc-engine's normalized/differenced Q15 FxLMS with Q14 weights, watchdog and
supervisor to RTL, extended to 1024/750 taps at 24 kHz. The filtered-x accumulator
is 64-bit and gradient shift is 34 (step divided by 32 for the longer filter).
Use `engine-live` / `engine-record` with a measured 750-word Q1.23 SHAT file;
input/path words are truncated to Q15 internally. Both require FXE1. Diagnostics
are appended as `engine_*` marker fields. The engine subtracts the gradient,
so check its physical output polarity separately from legacy FxLMS.
The app `kr260_axil_dma_engine` is deployed on **192.168.2.226**, with tool
`~/kr260_axil_dma/engine_test/kr260_anc_tool` (`-r /dev/uio5 -u /dev/uio4`,
rediscover after reload). Bundle: `kr260_dma/fpga/app_axil_dma_engine/`;
XSA: `kr260_dma/fpga/kr260_axil_dma_engine_top.xsa`. Bitstream SHA-256:
`af9a6ed91cac9429ca2b5aa36d0c84110490c7b0cc7c995dc833b7368a782b80`.
Vivado 2024.2 timing passed (setup 1.417 ns, hold 0.010 ns), independent
configured-C/RTL comparisons and all Xcelium units passed. On-device compile,
selftest, clock-check, bit-exact 48,000-sample Phase4, all three live-record
modes, and 30-second engine DDR capture passed with zero live faults/overflow.
The 24-second engine interval processed 576009 samples with zero saturation,
weight clamps, watchdog trips or supervisor resets at zero speaker gain.
Acoustic validation status is recorded in `lab/results/2026-10-14_anc_engine_port/`.
The initial physical engine trial at +0.25 output gain **failed**: error AC
RMS rose 31.10 dB, dominated near 11.2 kHz, with 24846 clipped raw error samples.
The upstream watchdog did not trip; zero internal saturation does not mean
the physical error ADC is unclipped. Final engine commands default to zero
output gain. Do not treat the failed +0.25 configuration as an accepted ANC
setting. Same-session FxLMS reduced AC RMS by 1.12 dB; Aurras delay-only raised
it by 1.61 dB. The board was left muted with ANC/host playback stopped.
Build/usage, deliberate port differences and comparison limitations:
`lab/guides/ANC_ENGINE_COMPARISON.md`. Do not infer acoustic performance from
the upstream synthetic benchmarks or the port's synthetic tuning test.

**anc-engine review (2026-10-14, after the 75% host-volume tone sweep):**
Recorded-input C replay exactly matches final board telemetry/sample counts
at all nine tones. Q14 per-update rounding creates an adaptation dead zone:
at 200 Hz all ~295 million candidate updates round to zero. Supervisor resets
also occurred at 300/700/900 Hz (10/11/2), despite zero DAC output. An isolated
Q24-weight prototype preserves nominal mu and passes a 24,000-frame RTL/C
comparison at the same 2059 clocks/sample. Modeled cancellation improves,
but this is **not a built/deployed or acoustically accepted change**. Production
RTL/tool/image remain unchanged. Review, protection/path-model findings and
next steps: `docs/anc_engine_port_review.md`; reproduction and prototype:
`lab/results/2026-10-14_anc_engine_review/`.

**Aurras fixed-filter comparison (2026-10-14):** The combined design now
also supports `CW_MODE=5`, a second live core implementing an adapted
Aurras delayed/inverted fixed FIR with 750 Q1.23 taps. It is not adaptive
FxLMS and does not use the error mic for coefficient updates. Use the
`kr260_anc_tool` commands `aurras-live` or `aurras-record` with a 750-line
IR file; do not feed it an FxLMS `shat` as its FIR. The new image identifies
as `FXA1` (`0x46584131`) and is deployed separately on 192.168.2.226 as
`kr260_axil_dma_aurras`, tool at
`~/kr260_axil_dma/aurras_test/kr260_anc_tool`. The tool rejects Aurras
commands on older `FXL1` images. Build and use notes:
`lab/guides/AURRAS_COMPARISON.md`; board evidence and initial acoustic
comparison: `lab/results/2026-10-14_aurras_port/`. FxLMS Phase4 remains
bit-exact on the new image. The initial Aurras fixed-delay trials raised
overall error-mic RMS at both output polarities, so treat it as a comparison
baseline, not a proven ANC improvement.

**Live-mode shutdown fix (built 2026-10-05; deployed 2026-10-06):**
`kr260_dma/fpga/app_axil_dma_drain/kr260_axil_dma_top.bit.bin` has SHA-256
`d8a4d7ed9f76cecffa1e1303a97af0e1acda950513ea54d779d5a1d175f2ca03`.
The arbiter now retains the active wrapper until its sample completes, fixing
an RTL-reproduced live-to-idle race that removes err_valid and triggers 0x4.
REC2 ABI and timeout thresholds are unchanged. RTL regressions and Vivado
passed (setup 1.382 ns, hold 0.010 ns). On 192.168.1.138, aarch64 tool
compile, selftest, clock/record checks, bit-exact Phase4, twenty short live
start/stop captures and a full 30-second live capture passed with zero live
faults, recording overflow or capture drops. Live checks used zero speaker
output gain; acoustic attenuation has not been retested with this image.
Matching XSA: `kr260_dma/fpga/kr260_axil_dma_drain_top.xsa`. Deployment/validation
scripts and evidence: `lab/results/2026-10-05_live_mode_drain_fix/`.
The active app on .138 is `kr260_axil_dma_drain`; matching tool:
`~/kr260_axil_dma/drain_test/kr260_anc_tool`. Discover UIO nodes dynamically
(currently registers uio6, DMA uio5). The earlier REC2 app remains available;
boot-default configuration was not changed.

**REC2 FIFO-fix image (built 2026-09-30; deployed 2026-10-01):**
`kr260_dma/fpga/app_axil_dma_rec2/kr260_axil_dma_top.bit.bin` has SHA-256
`6d57a94b8dabd7705212740bdc2f1d1761bb33253d73737ce60f32c605666858`.
It adds 256-frame recording packets, a 4096-frame FIFO, and an exact hardware
capture limit. The current `kr260_anc_tool.c` recording commands require this
REC2 image; they reject the older image below. Matching XSA:
`kr260_dma/fpga/kr260_axil_dma_rec2_top.xsa`. Build with
`kr260_dma/fpga/build_axil_dma_record.tcl`.

RTL tests, Vivado synthesis/implementation, timing (setup 1.266 ns, hold
0.010 ns), and the aarch64 tool compile/old-image rejection passed.
The board moved from 192.168.1.132 to **192.168.1.138**. REC2 is now
loaded as `kr260_axil_dma_rec2`; use the matching on-board tool
`~/kr260_axil_dma/rec2_test/kr260_anc_tool` (`-r /dev/uio6 -u /dev/uio5`).
Selftest, bit-exact Phase4, 30-second record, partial packets, ten 50 ms
process pauses, a 400 ms pause across capture termination, low-gain
loopback, play, and WAV loopback passed. All recording checks had zero
record overflow. **Two live-record attempts failed with `live_faults=0x4`**
while record overflow remained zero; full live-ANC acceptance has not passed.
The previous normal board app/tool and host `app_axil_dma` bundle remain
available and were not replaced. Do not use the old normal tool for REC2
recording. Evidence, `validation.json`, and validation scripts are under
`lab/results/2026-09-30_fifo_fix/`. Capture tests used 0.5 input gains;
live-record transport checks used zero ANC output gain.
A subsequent 300 Hz acoustic retry with fresh successful identification, 0.5
input gains and reversed 0.25 ANC output also failed with `live_faults=0x4`
and zero record overflow. No acoustic attenuation result is available; see
`lab/results/2026-10-01_153443_300hz_acoustic_anc_rec2/`.

A later 440 Hz trial completed with zero live faults/record overflow and
2.66 dB tone reduction (overall RMS increased 0.17 dB; six raw error samples
clipped). MATLAB/RTL replay matched all 287850 controller outputs exactly.
An independent speaker probe indicated effective path gain about 0.050–0.060
versus identified `shat` gain 0.567 at 440 Hz. Using that measured plant gain
while retaining the controller shat gives 3.41 dB model reduction and 2.73 dB
recorded-input replay reduction. Probe noise and a sticky playback-underflow
flag limit precision; this is not a full live-ANC acceptance pass or proof
of the cause of the identification mismatch. Evidence and reproduction:
`lab/results/2026-10-01_154021_440hz_acoustic_anc_rec2/difference_investigation/README.md`.

**Previous hardware-verified combined build (2026-09-28):**
`kr260_dma/fpga/app_axil_dma/kr260_axil_dma_top.bit.bin` is the
gain-enabled, DAC-identification-fix build. It matches the Vivado
`kr260_axil_dma.runs/impl_1/kr260_axil_dma_top.bin` binary (SHA-256
`b72c2ff9de82f0aae3e982b1251eb7157de0ba74d7b899033af72b99c4843f81`).
The corresponding XSA, `app_axil_dma` DTBO and shell JSON, build TCL,
RTL, and tool source are tracked. The working-tree RTL/tool now target the
REC2 candidate above; use the older revision together with this older image.
The tool source must be compiled
on the board; the checked-in bitstream is ready to copy into an `xmutil`
app bundle. This `.bit.bin` is intentionally tracked despite the general
`*.bin` ignore rule. If rebuilding, refresh it from the implementation
`.bin` and verify their hashes before committing.

## Hardware

Two boards, both `ubuntu`/`kria8964` (password in plaintext by repo
owner's choice -- see `lab/guides/RUNBOOK.md` §2 for the caveat):

- `192.168.1.138` (formerly `192.168.1.132`, changed 2026-10-01)
- `192.168.2.224`

They live on different lab subnets and have **not both been reachable at
the same time** historically -- ping both before assuming a board is
down. Both currently have `kr260_axil` and `kr260_axil_dma` deployed and
regression-verified (full pass: `selftest`, bit-exact `phase4` at
14.17 dB attenuation, bit-exact live `loopback`, `play`/`record`/
`wav-loopback`). SSH via `paramiko` with password auth, not plain `ssh`
(see RUNBOOK.md §2 for the exact snippet and the `sudo -S -p ''` piping
pattern needed for non-interactive root commands -- there's no TTY, so
plain `sudo` in a script hangs or fails).

Board `192.168.2.224` also has the newer gain-enabled combined build
deployed as the separate `kr260_axil_dma_gain` app, with a tool at
`~/kr260_axil_dma/gain_test/kr260_anc_tool`. The original
`kr260_axil_dma` app remains available. The current build includes
independent reference/error input gains, `live-record`, an unmuted
identification DAC probe, and a 4096-cycle fault timeout. Its 300 Hz host-audio
electrical-loop test achieved 31.3 dB and 69.6 dB tone reduction in
12 s and 20 s ANC runs; see `lab/results/2026-09-28_cable_tone/`.
One repeat encountered intermittent `live_faults=0x4`; treat such runs
as invalid. Host capture/playback streams must remain open across
identification and live ANC because restarting them changes loop delay.
The repeat script and plotting utility are in `lab/scripts/host_scripts/`.

**Board tools must be built on-device (aarch64)**, not cross-compiled
from an x86 dev machine -- `gcc -O2 -Wall -Wextra -o <tool> <tool>.c -lm
[-lpthread for kr260_anc_tool]`, run over the same SSH session.

Full operator references:
- `lab/guides/RUNBOOK.md` -- remote/headless operation, all boards,
  all designs, troubleshooting (§8 has known gotchas: bus-wedge risk on
  bad register writes, `~` expansion breaking under elevated `sudo -S
  bash -c`, the DMA-hang board-state issue).
- `lab/guides/LAB_GUIDE.md` -- physical setup (mic/speaker wiring,
  channel convention), identification, live testing, data capture, and
  the host-injected reference/error calibration procedure.
- `lab/scripts/board_scripts/README.md` -- the `~/kr260_axil_dma/`
  on-board bundle layout and the convenience scripts (`load_app.sh`,
  `quickcheck.sh`, `run_regression.sh`, `anc_*.sh`, `cal_*.sh`). These
  scripts' own internal `sudo` calls need a real TTY or passwordless
  sudo -- in an unattended/SSH-piped session, run their commands
  individually with `sudo -S` piping instead (RUNBOOK.md §8).

## Simulation (Cadence Xcelium, `xrun`)

Two separate suites, don't confuse them:

- **Core IP** (root `sim/`): `cd sim && ./run_x` is the main regression;
  `run_phase5_units.sh`/`run_phase5_synthetic.sh` run specific Phase 5
  testbenches. Needs `source $HOME/xc2403.env -64bit` first if not
  already in your environment.
- **KR260 board port** (`kr260_dma/fpga/sim/`): `run_units.sh` runs the
  audio-DMA-side unit tests (i2s playback/record streams, DAC CDC
  upsample, ctrl regs) against `kr260_dma/fpga/rtl/`+`tb/`. Invocation
  pattern for one-off/new testbenches (this is what actually works, confirmed
  during the live-shat-persistence investigation): source the env and
  run `xrun` in the *same* Bash call (env vars from `source` don't
  persist across separate tool invocations), from
  `kr260_dma/fpga/sim/results/` as the working directory:
  ```bash
  source $HOME/xc2403.env -64bit && xrun -64bit -sv -top <tb_name> \
    <file list> +vectors=<path> -l <log>
  ```

**Live regressions:** `kr260_dma/fpga/tb/tb_live_shat_persistence.sv`
checks loaded SHAT and 2000 bit-exact controller outputs.
`tb_live_mode_drain.sv` checks that switching out of live mode lets the current
sample finish without dropping its error-valid input (the 2026-10-05 fix for
an intermittent `live_faults=0x4` at live-record shutdown). Both are now wired
into `run_units.sh`; run them when touching the arbiter/core/live sequencing.
On hosts without Xcelium, a Verilator reproduction script is at
`lab/results/2026-10-05_live_mode_drain_fix/run_rtl.sh`.

## MATLAB reference model

`matlab/gen_fxlms_online_path_id_bittrue_fs_fixed_v2.m` generates the
bit-exact Q1.23 reference vectors used by essentially every regression in
this project (`matlab/matlab_out_bittrue_fixed_v2_24k/`: `shat_final_
q23_hex.txt`, `s_true_q23_int.txt`, `x_q23_int.txt`, `d_q23_int.txt`,
`y_q23_int.txt`, `e_q23_int.txt`). `sweep_fxlms_online_path_id_bittrue_
fs_fixed_v2.m` sweeps 8k/16k/24k sampling rates. Run via
`/home/harry/bin/matlab -batch "<script_name>"` (no `.m` extension, run
from `matlab/` or with the right path). New investigation scripts (e.g.
`investigate_live_zero_output.m`) are a fast, no-RTL-needed way to check
whether observed hardware/RTL behavior even *should* match a given
scenario before spending time simulating -- but a MATLAB prediction
alone is not proof; confirm root causes at the RTL level (see below).

## The most recent significant bug (read this before touching `live`)

`live -s shat.hex` on both `kr260_anc_tool` and `kr260_axil_tool`
silently never used the loaded secondary-path coefficients: `main()`
loaded `shat` in software *before* calling `cmd_live()`, whose first
action, `safe_init()`, pulses `CW_DMA_RESET` -- resetting the whole
shared FxLMS core (`anc_fxlms_24k_bram.sv`'s `CLR_ALL` walking clear
zeroes `shat` along with everything else). With `shat=0`, the adaptive
filter can never move off zero and `y_out` stays exactly `0` forever,
regardless of input -- a longstanding bug present since live mode was
first built, not something any particular refactor introduced. Root-
caused via RTL simulation (not just the MATLAB model, which predicted
saturation and was the clue something was wrong), fixed by moving the
shat load to *inside* `cmd_live()`, right after `safe_init()` returns.
Fixed and verified (RTL sim + real hardware + full regression) in both
`kr260_anc_tool.c` and `kr260_axil_tool.c`. Full writeup:
`docs/kr260_axil_live_anc_port.md` §12. If you're debugging "live ANC
does nothing," check this fix is still in place before looking anywhere
else.

## Working conventions in this repo

- **Only commit when the user explicitly asks.** Every commit in this
  project's history has been preceded by an explicit request -- don't
  commit proactively even after finishing a verified fix.
- **Check `git status` before staging.** Other concurrent sessions
  routinely leave Vivado-regenerated artifacts dirty in the tree
  (`.xpr` files, block-design `.../ui/` cache directories, in-progress
  review docs under `docs/`) -- don't sweep those into an unrelated
  commit; stage only the files your task actually touched.
- Rebuild/verify on real aarch64 hardware whenever a fix touches
  `kr260_*_tool.c` or RTL that ships to a board -- a clean x86 compile
  is necessary but not sufficient.
- When root-causing a hardware discrepancy against a MATLAB prediction,
  prefer confirming at the RTL level (Xcelium) over trusting the MATLAB
  model alone -- the shat-persistence bug above was only nailed down by
  reproducing it in an RTL testbench.
