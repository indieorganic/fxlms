# FPGA Phase-II Verification Guide

## 1. Scope

This guide verifies the Phase-II ZU15EG audio DMA loopback platform at four
levels:

1. Standalone custom-RTL simulation without Vivado.
2. Vivado block-design validation and complete FPGA synthesis/implementation.
3. PetaLinux access to the PL control registers and interrupts.
4. A bit-exact DDR-to-PL-to-DDR DMA transfer.

The Phase-II hardware path is:

```text
DDR source buffer
    -> AXI DMA MM2S
    -> audio_axis_loopback
    -> AXI DMA S2MM
    -> DDR destination buffer
```

The AMD AXI DMA and AXI infrastructure are contained in `design_1.bd`. The
custom `rtl/audio_axis_loopback.sv` module remains outside the BD and is
instantiated by `rtl/fpga_top.sv`.

I2S is not exercised in Phase II. Its constraints have been prepared, but its
top-level ports and audio interface belong to the later I2S integration phase.

## 2. Standalone RTL simulation

Run the custom logic with Cadence Xcelium:

```bash
cd /data/fxlms/sim
./run_phase2_loopback.sh
```

The script sources `/home/harry/xc2403.env` before invoking `xrun`.

Expected result:

```text
PASS: 257 64-bit frames looped back bit-exactly with backpressure
```

The test verifies:

- All 64 data bits and frame ordering.
- `TKEEP` propagation, including a partial final beat.
- `TLAST` propagation.
- Randomized source gaps.
- Randomized destination backpressure.
- No dropped, duplicated, or reordered transfers.

## 3. Rebuild the Phase-II Vivado design

Run the reproducible BD update and hardware-platform export:

```bash
cd /data/fxlms/fpga/audio_dma

/data/tools/Xilinx/Vivado/2024.2/bin/vivado \
  -mode batch -nolog -nojournal \
  -source scripts/build_phase2_dma_loopback.tcl
```

Expected status messages are:

```text
PHASE2_STATUS: COMPLETE
PHASE2_DMA_BASE: 0xA0020000
PHASE2_STREAM_WIDTH: 64
```

The script validates `design_1.bd`, regenerates its output products, selects
`fpga_top` as the project top, and exports `audio_dma_phase2.xsa`.

Run the complete project synthesis check:

```bash
/data/tools/Xilinx/Vivado/2024.2/bin/vivado \
  -mode batch -nolog -nojournal \
  -source scripts/check_phase2_rtl.tcl
```

Expected result:

```text
PHASE2_RTL_CHECK: COMPLETE
```

The verified Phase-II build completed synthesis with zero errors and zero
critical warnings.

## 4. Implementation and bitstream checks

Open the project when an interactive review is required:

```bash
cd /data/fxlms/fpga/audio_dma
/data/tools/Xilinx/Vivado/2024.2/bin/vivado audio_dma.xpr
```

Confirm before generating the bitstream:

- The selected device is `xczu15eg-ffvb1156-2-i`.
- The project top is `fpga_top`.
- `audio_axis_loopback` is above and outside `design_1` in the hierarchy.
- DMA MM2S and S2MM memory masters reach PS `S_AXI_HP0_FPD`.
- DMA AXI-Lite is reachable from `M_AXI_HPM0_FPD` at `0xA0020000`.
- MM2S and S2MM interrupts reach `pl_ps_irq0` through the interrupt concat.
- The timing summary contains no failing paths.
- The final DRC contains no errors.
- All implemented top-level I/O ports have valid package and I/O-standard
  constraints.

Run synthesis, implementation, and bitstream generation. Export a new XSA with
the bitstream for the PetaLinux hardware description.

## 5. PetaLinux register smoke test

After rebuilding PetaLinux from the Phase-II XSA and booting the SD card, inspect
the hardware mappings and interrupts:

```bash
cat /proc/iomem
cat /proc/interrupts
```

Read the Phase-I build signature:

```bash
devmem 0xA0000004 32
```

Expected value:

```text
0x46584C31
```

Check scratch-register write and readback:

```bash
devmem 0xA0000000 32 0x12345678
devmem 0xA0000000 32
```

Expected readback is `0x12345678`.

Exercise the active-high DMA reset request:

```bash
devmem 0xA0000008 32 1
devmem 0xA0000008 32 0
```

Inspect the AXI DMA status registers:

```bash
devmem 0xA0020004 32  # MM2S status
devmem 0xA0020034 32  # S2MM status
```

After reset, the channels are normally halted. No internal, slave, or decode
error bits should be asserted.

`devmem` is suitable for register inspection, but not for supplying arbitrary
cached userspace memory to the DMA.

## 6. DMA buffer requirements

The hardware loopback test needs physically contiguous, DMA-visible buffers and
correct cache synchronization. Use one of these controlled interfaces:

- A kernel DMA-proxy driver.
- A reserved-memory-backed `udmabuf` device.
- A project-specific platform driver exporting coherent DMA buffers.

Do not program the DMA with an ordinary `malloc()` address or an arbitrary
cached `/dev/mem` mapping. The software must obtain the DMA/bus address from the
buffer driver and perform the driver's CPU-to-device and device-to-CPU cache
synchronization operations.

Use two non-overlapping buffers:

- Source buffer for MM2S.
- Destination buffer for S2MM, initialized to a recognizable fill pattern.

## 7. Audio frame format

Each DMA beat is one 64-bit stereo audio frame:

| Bits | Definition |
|---:|---|
| `23:0` | Channel 0 signed Q1.23 sample |
| `31:24` | Channel 0 flags |
| `55:32` | Channel 1 signed Q1.23 sample |
| `63:56` | Channel 1 flags |

Normal transfer sizes are multiples of eight bytes:

```text
transfer_bytes = frame_count * 8
```

An example deterministic source pattern is:

```text
frame[0] = 0x5A100000A5001000
frame[1] = 0x5A100003A5001001
...
```

WAV input must be converted to this internal Q1.23 frame format before MM2S.
Captured frames must be unpacked and converted back to the selected WAV PCM
format after S2MM.

## 8. DMA transaction sequence

For every loopback transaction:

1. Reset the MM2S and S2MM channels.
2. Clear pending DMA status and interrupt bits.
3. Program the S2MM destination address.
4. Start the S2MM channel.
5. Program the MM2S source address.
6. Start the MM2S channel.
7. Write the S2MM transfer length.
8. Write the MM2S transfer length.
9. Wait for both completion interrupts or poll both idle bits with a timeout.
10. Synchronize or invalidate the destination buffer for CPU access.
11. Compare every destination byte against the source.

S2MM must be armed before MM2S so the return path can accept the first frame.
On timeout, dump both DMA status registers before resetting the channels.

## 9. Test matrix

Run the following sizes to exercise burst boundaries and repeated operation:

| Test | Frame count |
|---|---:|
| Single frame | 1 |
| Less than one burst | 7 |
| Exactly one burst | 16 |
| Burst plus one | 17 |
| Multiple bursts | 257 |
| Large buffer | `1 MiB / 8` |
| Restart and recovery | 10,000 transfers |

For every test verify:

- Source and destination match byte-for-byte.
- Both channels return to idle.
- No DMA internal, slave, or decode error is reported.
- The expected completion interrupts occur.
- No timeout or kernel warning occurs.
- The next transaction succeeds without rebooting or reprogramming the PL.

Also exercise reset, an intentionally invalid descriptor, a timeout/recovery
path, and the shortest supported final buffer.

## 10. Long-run acceptance test

For platform qualification:

1. Generate a deterministic stereo WAV or raw-frame stimulus.
2. Convert it into the 64-bit Phase-II format.
3. Transfer and compare it continuously for at least 30 minutes.
4. Monitor DMA error bits, interrupt counts, timeouts, and kernel messages.
5. Record the XSA/build identifier, buffer sizes, iteration count, and result.

Phase II passes when the DDR-to-PL-to-DDR loopback remains bit-exact with no
dropped, duplicated, reordered, or corrupted frames, no DMA response errors,
and reliable recovery across repeated transfers.
