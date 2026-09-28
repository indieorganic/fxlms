# `kr260_axil_dma` follow-up review

This report records hardware, RTL, clock-domain, DMA, device-tree, and
verification issues found in the Claude rework of `kr260_axil_dma`. Software
tool compatibility is intentionally excluded from this review.

The current Vivado log shows that synthesis, implementation, DRC, and
bitstream generation complete. That establishes buildability, but it does not
prove correct CDC behavior, continuous audio streaming, or reliable recovery
from transfer faults.

## 1. AXI4-Stream `tkeep` has an incorrect driver

In `rtl/kr260_axil_dma_top.sv`, both DMA `tkeep` nets are assigned `8'hFF`.
The S2MM `tkeep` is an input to the top-level RTL and may be tied off because
the record stream always emits complete 64-bit beats. The MM2S `tkeep` is an
output of the AXI DMA, however, so assigning it locally creates a competing
driver on the DMA output net:

```systemverilog
assign dma_mm2s_tkeep = 8'hFF;
assign dma_s2mm_tkeep = 8'hFF;
```

Remove the MM2S assignment. Keep the DMA output connected to a passive wire,
or consume it explicitly in the playback stream. Keep the constant only on
the S2MM input side. Add a synthesis/lint assertion that no MM2S output has a
second driver.

## 2. FIFO fault indications cross clock domains unsafely

The following signals are generated outside `pl_clk` but are consumed by the
AXI-Lite status bank and/or the `pl_clk` fault monitor without a synchronizer:

- `record_fifo_overflow` from the `audio_clk` write side of
  `i2s_record_stream`.
- `playback_fifo_underflow` from the `audio_clk` side of
  `i2s_playback_stream`.
- `dac_cdc_overflow` from the `audio_clk` write side of
  `audio_dac_cdc_upsample`.
- `dac_cdc_underflow` from the `audio_clk_tx` read side of
  `audio_dac_cdc_upsample`.

These are pulse or level signals with asynchronous timing relative to the
consumer. A pulse can be missed or metastable, and a metastable status bit can
spuriously force the WAV output silent.

The fix should be structural:

1. Latch each fault in its source clock domain.
2. Synchronize the latched level through two flip-flops into `pl_clk`.
3. Clear the source latch through a synchronized clear request, or reset it
   only when the corresponding FIFO/reset domain is restarted.
4. Use only the synchronized levels in `kr260_axil_regs` and
   `audio_fault_monitor`.

Do not synchronize a one-cycle pulse directly and rely on the destination
clock being faster.

## 3. WAV playback has a starvation-to-silence failure mode

`i2s_playback_stream` uses a 16-entry asynchronous FIFO. The userspace path
feeds it through sequential simple-mode DMA transfers, while the DAC path
continues consuming samples at the audio rate. Any gap between DMA chunks can
empty the FIFO. `audio_dac_cdc_upsample` also has a small four-entry FIFO and
reports underflow during startup or a prolonged gap.

The top-level `fault_a2` signal includes live FIFO faults, and
`wav_force_silence` forces both WAV DAC channels to zero when `fault_a2` is
asserted. Consequently, one transient startup or inter-chunk underflow can
silence the rest of a WAV playback session.

Recommended design changes:

- Add an explicit WAV prefill state. Do not enable the DAC source until a
  programmable number of playback frames are present.
- Increase the playback FIFO depth and retain enough margin for DMA and Linux
  scheduling jitter.
- Prefer a continuously queued ring buffer or scatter-gather DMA over
  sequential one-transfer-at-a-time simple DMA.
- Separate a recoverable WAV starvation indication from the fatal ANC fault
  path. A transient WAV underflow should stop or restart the WAV stream in a
  defined way rather than silently latching the DAC off forever.
- Add a test that deliberately inserts a software gap between DMA chunks and
  verifies the documented behavior.

## 4. WAV reset and DMA reset need an explicit sequencing contract

`wav_fabric_reset` resets the custom record/playback stream logic, while the
AXI DMA itself is reset by software through its AXI-Lite control register.
These are separate reset mechanisms. If the stream FIFO is reset while the DMA
channel is active, or if the DMA is reset while a stream beat is pending, the
two sides can disagree about the current packet and TLAST boundary.

The design should define and enforce this sequence:

1. Stop accepting new WAV data.
2. Stop or reset both AXI DMA channels.
3. Assert `wav_fabric_reset` long enough for both custom FIFO domains to reset.
4. Release the custom reset and wait for synchronized reset deassertion.
5. Clear status latches.
6. Re-enable the selected stream and start DMA.

Add assertions or a directed simulation covering reset during an active MM2S
and S2MM transfer. The current comments describe the intended relationship,
but the RTL does not handshake reset completion with the DMA controller.

## 5. Record packetization is intentionally one frame per TLAST

`i2s_record_stream` asserts `m_tlast` on every 64-bit stereo frame. This makes
the software issue one S2MM transfer per frame. It avoids an early TLAST
terminating a larger simple-mode transfer, but it also makes the record path
dependent on Linux issuing approximately 24,000 DMA transactions per second.

This is a fragile real-time requirement. The design should either:

- emit TLAST only at a documented multi-frame packet boundary and make the
  S2MM length/packet policy match it, or
- retain one-frame packets but prove the worst-case software scheduling margin
  with an instrumented stress test and a sufficiently deep record FIFO.

The verification plan must include CPU load, scheduler jitter, and a long
recording. A short quiet recording is insufficient evidence.

## 6. Physical address width and cache coherency are not enforced

The DMA IP is configured with a 32-bit address width, while the userspace tool
reads a 64-bit UDMA-BUF physical address and truncates it when programming
`MM2S_SA`/`S2MM_DA`. The hardware bundle must guarantee that the allocated
buffer lies below 4 GiB, or the DMA must be widened.

The software memory barrier is not a cache flush. The UDMA-BUF mapping must be
explicitly coherent/non-cacheable, or the transfer path needs cache
maintenance before MM2S and after S2MM. Document and verify both properties on
the target Ubuntu kernel.

## 7. Device-tree generation is not reproducible

XSCT emits Xilinx-specific compatibles and the current flow manually patches
the DMA and register nodes to `generic-uio` before compiling `pl.dtbo`. A
future DT regeneration can silently restore the original compatibles, causing
different kernel driver binding and different UIO enumeration.

Add a checked-in post-processing script that:

- verifies exactly one AXI DMA node and one register-bank node;
- rewrites their compatibles to `generic-uio`;
- removes properties that would bind an unintended kernel driver;
- compiles the overlay;
- fails if the resulting DTB does not contain the expected addresses and
  compatible strings.

Record the final DTBO hash beside the bitstream hash for every hardware test.

## 8. Verification claims need reconciliation

The design report currently states that WAV playback, recording, and
wav-loopback were all verified. The Stage C commit history also records that
recording/wav-loopback hung on board `192.168.2.226` during an earlier test.
The report should distinguish:

- tests completed on a specific bitstream and DTBO hash;
- tests that passed only after a board power cycle or environment reset;
- tests that remain open;
- known board-state or kernel dependencies.

At minimum, retain logs for:

- `xmutil loadapp` and overlay status;
- UIO address/name mapping;
- DMA status before and after each transfer;
- sticky FIFO status;
- long-run playback and record results;
- reset-injection and CPU-load tests.

## Suggested follow-up order

1. Remove the MM2S `tkeep` driver and rebuild.
2. Implement source-domain sticky fault latches and synchronized status paths.
3. Add WAV prefill/starvation handling and a reset sequencing test.
4. Stress record packetization and playback under Linux load.
5. Automate DT patching and hash the generated overlay.
6. Re-run the complete hardware campaign and update the verification section
   only from reproducible logs.
