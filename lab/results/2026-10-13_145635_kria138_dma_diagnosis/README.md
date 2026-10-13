# kria (.138) DMA recording diagnosis — 2026-10-13

The boot-default `kr260_axil_dma_drain` image was correct, but its DMA receive channel was stalled after reboot. Reloading the same image recovered recording without rebooting the board.

## Evidence

- Firmware SHA-256: `d8a4d7ed9f76cecffa1e1303a97af0e1acda950513ea54d779d5a1d175f2ca03`; REC2 capability `0x52454332`; audio clock locked.
- Dynamically discovered register UIO `/dev/uio5` and DMA `/dev/uio4`. DMA buffer exists at physical address `0x37c00000`, size 4 MiB.
- Before reload, a 513-frame capture failed at DMA frame 0. The FPGA counted all 513 capture frames; no recording overflow occurred for this short capture. S2MM status was `0x0` before and after failure (no idle, halted, completion, or error indication).
- `xmutil unloadapp` then `xmutil loadapp kr260_axil_dma_drain` restored successful 513-frame recording.
- A subsequent 30-second recording completed all 720000 frames, with zero live faults, recording overflow, ADC/DAC overflow/underflow, and capture drops. Both mono 24-bit, 24 kHz WAVs were retrieved and validated (see `recovery_validation.json`). No speaker stimulus was played.
- Boot ID remained `f95088ad-3eb9-424d-a5b4-59c969b420f0`, confirming recovery without a reboot. Drain remains active and configured as the boot default. Recording cleanup disables audio output.

## Interpretation and limitations

This isolates the observed failure to a recoverable initialization/runtime state of the DMA path rather than selection of the older REC2 versus drain image. The earlier long-capture FIFO overflow is consistent with the stalled DMA failing to drain samples; the small capture failed even without overflow.

The exact boot/reset sequencing cause is not established. Reload resets multiple components, so recovery alone cannot distinguish a DMA reset/clock sequencing issue from other platform initialization effects. This is a recovery, not a permanent boot fix; reboot repeatability and acoustic ANC performance were not tested here. The older RUNBOOK case with identical status required a physical power cycle, whereas this occurrence recovered with PL reload.

Scripts: `diagnose.py` (initial failure), `reload.py` (recovery), `verify_recovery.py` (30-second verification). Text logs preserve register and status evidence. No RTL, deployed tool, or boot configuration changes were made during diagnosis.
