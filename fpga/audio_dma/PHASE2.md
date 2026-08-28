# Phase II DMA loopback

Phase II adds a simple-mode AMD AXI DMA data plane while keeping all reusable
audio RTL outside `design_1.bd`.

## Architecture

`design_1.bd` contains only infrastructure:

- AXI DMA with 64-bit MM2S and S2MM channels, 16-beat maximum bursts.
- A two-input SmartConnect from both DMA memory masters to PS `S_AXI_HP0_FPD`.
- The Phase-I control SmartConnect extended to the DMA AXI-Lite interface.
- MM2S and S2MM interrupts combined with the Phase-I test interrupt.
- Exported `M_AXIS_MM2S` and `S_AXIS_S2MM` interfaces.

The plain-SystemVerilog `rtl/audio_axis_loopback.sv` is instantiated by
`rtl/fpga_top.sv`, above the BD. It is a one-entry elastic buffer that preserves
all 64 data bits, `TKEEP`, and `TLAST` under arbitrary backpressure. This is the
replaceable boundary for the Phase-III FxLMS wrapper.

The DMA AXI-Lite base is `0xA0020000`. The frame format is:

| Bits | Meaning |
|---:|---|
| 23:0 | Channel 0 signed Q1.23 sample |
| 31:24 | Channel 0 flags |
| 55:32 | Channel 1 signed Q1.23 sample |
| 63:56 | Channel 1 flags |

## Build and verification

From `fpga/audio_dma`:

```sh
vivado -mode batch -source scripts/build_phase2_dma_loopback.tcl
vivado -mode batch -source scripts/check_phase2_rtl.tcl
```

The first command updates and validates `design_1.bd`, regenerates its products,
selects `fpga_top` as the project top, and writes `audio_dma_phase2.xsa`. The
second runs the IP out-of-context jobs and full top-level synthesis.

The custom RTL has no Vivado dependencies. Run its randomized standalone
Xcelium regression with:

```sh
cd sim
./run_phase2_loopback.sh
```

The test sends 257 frames with randomized source gaps and sink backpressure,
including a partial final beat, and checks data, `TKEEP`, ordering, and `TLAST`.

## Linux integration boundary

Use the standard Linux `xilinx_dma` driver with a DMA-capable userspace buffer
allocator (for example, a reserved-memory-backed UIO/udmabuf platform selected
for the PetaLinux build). Software must submit byte counts that are multiples of
eight except when deliberately testing final `TKEEP` behavior. WAV conversion
packs PCM into the frame format before MM2S and unpacks captured S2MM frames.
Cache maintenance and physical-address discovery belong in the chosen kernel
buffer driver; `/dev/mem` access to arbitrary cached userspace memory is not a
safe DMA interface.
