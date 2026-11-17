# ANC3: three-controller KR260 Vivado project

Open `kr260_dma/fpga/kr260_anc3/kr260_anc3.xpr` in Vivado 2024.2.
The top is `kr260_anc3_top`; the hardware version is **ANC3 / 0x414e4333**.
This is a separate persistent project with its own block design and build products.

| Controller | CW_MODE | Coefficient readback bank |
|---|---:|---:|
| FxLMS | 2 | 0 |
| anc-engine | 6 | 2 |
| Reference-only FIR | 7 | 3 |

There is exactly one instance of each controller. Aurras is removed from the
source list, output/ownership mux and hardware. Mode 5 is reserved, produces no
ANC capture marker, and forces DAC silence after audio-domain synchronization.
Bank 1 reads zero. The synthesis build checks the three core instances and
rejects any remaining Aurras instance.

The design retains the shared I2S interface, WAV DMA record/playback, Phase4,
transaction-draining handover, engine raw-error guard, and synchronized replay
capture infrastructure. Three-signal replay supports FxLMS and reference-only;
engine uses its existing capture/diagnostic interface. Test plant and path-ID
logic are infrastructure, not additional ANC controllers.

Reference-only uses the existing 256-tap frozen FIR with its typed manifest and
direct DAC mapping. The output gain register enables/mutes this mode; it does
not rescale the FIR output. The error mic is used for measurement, not FIR
adaptation. The November 17 offline improvement experiment did not promote
new coefficients; this project does not change that decision. Engine objective
0 remains the default. Guard thresholds are unchanged.

## Build and package

From the repository root:

```sh
# Only when the project directory does not already exist:
python3 kr260_dma/fpga/create_anc3_project.py

/data/tools/Xilinx/Vivado/2024.2/bin/vivado -mode batch \
  -source kr260_dma/fpga/build_anc3.tcl \
  -log lab/results/2026-11-17_anc3_project/vivado.log \
  -journal lab/results/2026-11-17_anc3_project/vivado.jou \
  > lab/results/2026-11-17_anc3_project/build_console.log 2>&1
python3 kr260_dma/fpga/package_anc3.py
```

Build output is `kr260_anc3/kr260_anc3.runs/impl_1/kr260_anc3_top.bin`;
the matching hardware export is `kr260_dma/fpga/kr260_anc3_top.xsa`.
The separate bundle is `kr260_dma/fpga/app_anc3/`, intended app name
`kr260_anc3`. The packaged binary deliberately retains the filename
`kr260_axil_dma_top.bit.bin` referenced by the reused device-tree overlay.
Register/DMA addresses and interfaces are unchanged. The bundle manifest
records the actual image, overlay, XSA, top and tool hashes.

Use `kr260_dma/sw/kr260_anc3_tool.c` with this image. It accepts only ANC3,
rejects Aurras commands before opening devices, and retains the existing
FxLMS/engine/reference manifest and guard requirements. Compile on the board:

```sh
gcc -O2 -Wall -Wextra -Werror -o kr260_anc3_tool kr260_anc3_tool.c -lm -lpthread
```

Rediscover UIO devices after any future image load. Earlier tools/images remain
separate; this work does not load a new image on the board.

## Verification

Evidence is in `lab/results/2026-11-17_anc3_project/`.

- `kr260_dma/fpga/sim/run_anc3.sh`: reference-only coefficient readback,
  bit-exact output, direct DAC mapping, mute and limiter behavior; controller
  handover in both directions, reserved-mode silence and engine guard retention.
- Typed-manifest valid/mismatch tests and six reference-only decoder tests,
  including ANC3 version decoding.
- Clean `-Wall -Wextra -Werror` tool builds on x86 and real aarch64 hardware;
  Aurras rejection checked without accessing hardware registers.
- Vivado checks exact synthesized core inventory, completes bitstream/XSA
  generation and requires nonnegative setup and hold slack before packaging.

The result README records the completed build status and timing. These are
implementation checks; ANC3 has not been deployed or acoustically validated.
