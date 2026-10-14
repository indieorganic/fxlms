# Aurras fixed-filter comparison on KR260

## Current workflow: FXE3

The current candidate is **FXE3**, built as `kr260_axil_dma_engine3_top.xsa`
and packaged separately in `app_axil_dma_engine3/`. Use the matching tool.
Current commands, gain/manifest requirements, protection, and build instructions:
[FXE3 operator reference](../../docs/shared_anc_fxe3.md).
The FXE2 bundle remains available as the established engine comparison baseline.

## Historical workflow below

The following records the original port and experiments. Its FXA1/FXE1 build
destinations, old fitter signatures, and command examples are historical; do not
run them with the current tool.

The combined design now assigns `CW_MODE=5` to a second live processing core.
It implements the **delayed, inverted reference plus measured-impulse-response
convolution** used by [Aurras](https://github.com/matthewcaren/aurras), adapted
to the KR260's 24 kHz Q1.23 stream, shared I2S front end, output limiter and
DDR raw-ADC recorder. The original source revision is
`d92ab9c65ff81fd01b80be4e50821253ddd69e09`; its MIT license is copied to
`kr260_dma/fpga/rtl/AURRAS_LICENSE.txt`. Aurras has no FxLMS coefficient
adaptation or live use of the error microphone. This is a **fixed-filter**
baseline, not a second adaptive ANC algorithm.

The KR260 core implements 750 impulse taps (31.25 ms) with one serial MAC,
about 1502 PL clocks/sample at 100 MHz. Aurras's original convolution uses
24,000 taps and eight parallel products, so the port is deliberately shorter.
The original design's separate all-pass speaker-phase IP is not included;
its phase response must be represented in the uploaded FIR if needed.
Build the combined image with Vivado **2024.2**:

```bash
cd kr260_dma/fpga
/data/tools/Xilinx/Vivado/2024.2/bin/vivado -mode batch -source build_axil_dma_record.tcl
```

The current build TCL includes the third anc-engine core, sets the `FXE1`
version ID and checks setup/hold timing. It writes
`kr260_axil_dma_engine_top.xsa`; copy the implemented
`kr260_axil_dma/kr260_axil_dma.runs/impl_1/kr260_axil_dma_top.bin` to
`app_axil_dma_engine/kr260_axil_dma_top.bit.bin` and confirm the hashes
match. The earlier two-core FXA1 bundle remains at
`kr260_dma/fpga/app_axil_dma_aurras/`. See `ANC_ENGINE_COMPARISON.md`
for the current build and three-core workflow.
The existing coefficient upload register feeds both cores; mode 5 interprets
the 750 loaded words as its FIR `h`, and outputs `-h*x`. Do **not** load an
FxLMS `shat` file as `h`: `shat` estimates the speaker-to-error path `S`, while
this filter needs an estimate of the reference-to-error path divided by `S`.
The reference channel supplies `x`; the error channel is recorded but does not
drive the fixed core. Delay is encoded by leading zero taps in `h`.

Aurras's unconvolved mode can also be represented by one nonzero FIR tap:
`make_aurras_delay_ir('delay_ir.hex',12,0.1)` creates a low-level delayed,
inverted reference. This isolates delay and polarity from room filtering.

## Prepare the filter

1. With ANC off, record both raw ADC channels while playing broadband noise
   from the host. Keep the microphones and speaker fixed. Use a fresh
   secondary-path identification file for the same setup and gain settings.
2. Generate a 750-line Q1.23 FIR file in MATLAB:

   ```matlab
   make_aurras_ir('off_left.wav','off_right.wav', ...
                  'fresh_id_shat.hex','aurras_ir.hex',8)
   ```

   The script uses the first three seconds (the ANC-off baseline of a
   `live-record` capture), and estimates `P/S` from its cross spectrum and the measured
   secondary path, adds the requested causal delay, then keeps the first 750
   taps. Inspect its reported discarded impulse energy. A large fraction means
   the result cannot be represented well by this causal, 31 ms filter. The
   estimated ratio is sensitive to speaker-path nulls and to a mismatch
   between the identified path and actual playback gain; this method is a
   starting point for measurement, not a guaranteed ANC controller.

   A dry run on the 2026-10-13 `preflight_left/right.wav` and
   `fresh_id_shat.hex` discarded **96.7%** of the estimated impulse energy
   with eight samples of added delay. At 100 samples (4.17 ms), it discarded
   only 0.7%, but that much delay may erase the acoustic lead needed for
   cancellation. This is a useful feasibility warning: check the actual
   primary/secondary path timing before playing that generated filter.

   `predict_aurras_ir.m` applies the generated FIR and measured `shat` to
   this same ANC-off recording. It predicts **-0.47 dB** AC RMS reduction
   for eight samples of added delay and **-0.99 dB** for 100 samples
   (negative means louder). This is only a linear model using the identified
   path; it does not establish the actual acoustic result. It does indicate
   that these two candidate filters are poor choices for a first speaker test.
   The simple 12-sample delay filter at 0.1 gain predicts **+1.03 dB** AC
   RMS reduction on the same baseline under the same model. It is a better
   low-level starting probe, subject to verifying actual speaker polarity
   and gain on the board.

## Run the comparison

These commands require a **new bitstream built from this source** and a
matching on-board `kr260_anc_tool`. Existing deployed images treat mode 5 as
idle, so do not run the new commands on an old image. Use a low output gain
first and verify the speaker level before increasing it.

```text
kr260_anc_tool aurras-record -s aurras_ir.hex -o aurras_run -t 20 -g 2097152
kr260_anc_tool live-record   -s fresh_id_shat.hex -o fxlms_run -t 20 -g -2097152
```

Match the physical output polarity and **measured** output level before
comparing algorithms; the displayed example gains are only illustrative.
The Aurras core already negates its convolution. Keep the same host stimulus,
microphone locations, gains, and analysis windows. Compare late and early
error-mic AC RMS, 180–1000 Hz non-tone band power, 300/440/600 Hz bands,
clipping, and faults. The raw DDR capture and hardware markers provide the
same measurement path in both modes. A fixed filter may work at one position
but cannot adapt to a moved reference microphone or changing acoustic path;
that response is itself a useful part of the comparison.

Current state: the new core passed Xcelium/Verilator tests, Vivado 2024.2
synthesis/implementation/timing, board self-tests and silent live capture.
The FXA1 image is deployed as `kr260_axil_dma_aurras` on 192.168.2.226.
An initial fixed-delay acoustic comparison found higher error-mic RMS for
both Aurras output polarities; FxLMS gave a small overall reduction. See
`lab/results/2026-10-14_aurras_port/README.md` for the measured results,
limitations and reproduction scripts.
