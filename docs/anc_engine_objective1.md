# anc-engine objective-1 FPGA experiment — 2026-10-15

## Status

A separate objective-1 FXE3 image was built and tested on 192.168.2.226.
Digital verification passed, but its first TCAR acoustic trial at the existing
settings tripped the external DAC guard. **It is experimental and is not the
recommended active image. Objective 0 was restored.**

Bundle: `kr260_dma/fpga/app_axil_dma_engine3_obj1/`.
XSA: `kr260_dma/fpga/kr260_axil_dma_engine3_obj1_top.xsa`.
Board app: `kr260_axil_dma_engine3_obj1`.
Board tool: `/home/ubuntu/kr260_axil_dma/engine3_obj1_test/kr260_anc_tool`.
Bitstream SHA-256:
`6a16b60b87e395b654338abcce159fabf7f1fb7f9808d4c64876a9e74355f215`.

The register ABI remains **FXE3, 0x46584533**. That register alone does not
identify the objective. Check the named loaded app and installed bitstream
hash against its manifest. The baseline `kr260_axil_dma_engine3` bundle and
app remain intact.

## Implementation

`kr260_axil_dma_top.sv` now exposes `ENGINE_UPDATE_OBJECTIVE`, default 0,
and passes it explicitly to `anc_engine_core.UPDATE_OBJECTIVE`.
The core's existing objective-1 logic applies matched DC rejection and a
first-order low-pass to error and filtered reference used for adaptation.
DC-estimator shift is 8; low-pass shift is 2. Output and physical guard
remain unfiltered. No changes were made to the core arithmetic or default
objective. Filter lengths, Q24 weights, mu and sample rate are unchanged.

The build script takes optional arguments `<isolated-fpga-root> <objective>`.
It always sets the top generic explicitly, including objective 0, to avoid
accidentally inheriting a previous experiment. Nonzero objectives receive
separate XSA names. The packager creates a separately named bundle and
records the objective and source hashes. The shared-top regression checks
parameter propagation and runs objectives 0 and 1.

## Rebuild

Run from the repository root. Use a fresh build directory; do not reuse an
unrelated or concurrently active build tree.

```bash
mkdir -p /tmp/kr260_objective1_build
cp -a kr260_dma/fpga/kr260_axil_dma kr260_dma/fpga/rtl \
  kr260_dma/fpga/ip_repo kr260_dma/fpga/kr260_axil_dma.xdc \
  /tmp/kr260_objective1_build/
/data/tools/Xilinx/Vivado/2024.2/bin/vivado -mode batch \
  -log /tmp/kr260_objective1_build/vivado.log \
  -journal /tmp/kr260_objective1_build/vivado.jou \
  -source kr260_dma/fpga/build_axil_dma_record.tcl \
  -tclargs /tmp/kr260_objective1_build 1
/usr/bin/python3 kr260_dma/fpga/package_engine_objective.py \
  /tmp/kr260_objective1_build --objective 1
```

Place Vivado options **before `-tclargs`**. Check the synthesis report for
both `ENGINE_UPDATE_OBJECTIVE bound to: 1` and core
`UPDATE_OBJECTIVE bound to: 1`. Packaging requires a completed build log.

## Verification

- Independent configured C versus RTL objective-1 reference: bit-exact pass;
  1024 controller taps, 750 SHAT taps, 24 kHz, maximum 2059 clocks/sample.
- Xcelium shared-top ownership/readback/guard test: objectives 0 and 1 pass,
  including explicit parameter propagation assertion.
- Xcelium physical guard regression: pass.
- Vivado synthesis, implementation and bitstream: pass; setup slack 1.170 ns,
  hold slack 0.011 ns; all user-specified timing constraints met.
- On-board aarch64 tool build, self-test, clock and short recording: pass.
- Phase4: 48,000 samples bit-exact, 14.17 dB digital-model attenuation.
- Silent captures for all three cores, full 720,000-frame engine recording,
  engine-live and output-snapshot capture: pass, zero transport faults.

The initial `xmutil loadapp` returned `load Error: -1`; the deployment script
correctly rejected it. A repeat deployment succeeded. Cause of the initial
failure was not established. The deployed bitstream hash was verified.

## Acoustic result and limitation

Test settings: filtered TCAR, host 75%, input gains 0.5/0.5, mu 24576,
output gain +0.015625, limiter 65536, external DAC guard 58982. The same-day
fresh SHAT and identification gain metadata were reused for both images;
no subsequent physical setup change was reported. Every run used a matched
full-length ANC-off replay, with final eight-second scoring for valid runs.

Objective 1 tripped the DAC guard at 3.439 seconds after command start,
approximately 0.44 seconds after ANC began. Observed DAC peak was 60448 Q23.
The guard muted output; all 720,000 raw frames were retained, transport was
valid, but ANC markers/capture were invalid. **No objective-1 attenuation
result is accepted.** Raw microphone clipping count was zero.

Final counters showed internal output saturation and weight clamps. These
counters cover the entire run, including continued adaptation after the
external mute; they do not establish the pre-trip cause or timing. The
built-in raw-error hardware guard did not trip; the independent external
DAC guard did. No protection limits were relaxed. The second objective-1
trial was skipped, objective 0 restored, and a final baseline control run
was taken. This failure applies to the tested settings and does not prove
objective 1 cannot work with a different adaptation configuration.

Evidence, deployment/rollback scripts, raw captures, plots and results:
`lab/results/2026-10-15_engine_objective1/`. No commit was made.

## Small-mu follow-up

`lab/results/2026-10-15_objective1_small_mu/` tests the same image/gains/guards
with mu 256, 512, 1024 in ascending order. Mu 256 and 512 completed 24 seconds
without saturation, clamps or guard trips. Matched 180–1000 Hz reductions were
0.698 / 0.605 dB; 180–300 Hz reductions were 1.414 / 1.459 dB. These are single
trials and do not establish superiority over objective 0.

Mu 1024 hit the external DAC guard about 15.4 seconds into ANC (peak 60512,
threshold 58982); mu 2048 was skipped. No raw microphone clipping occurred.
The tool's capture_valid=1 did not reflect this external guard event: always
combine marker validity with the independent guard report. The runner rejected
the run correctly. Objective 0 was restored; mu 256 is a candidate for a later
interleaved confirmation, not a promoted production setting.
