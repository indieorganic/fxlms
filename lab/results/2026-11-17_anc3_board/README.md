# ANC3 FPGA deployment and validation — 2026-11-17

Deployed commit `a7a662e` to `192.168.2.226` as the separate app `kr260_anc3`.
Previous app was `kr260_axil_dma_drain`; its bundle and the other apps remain
available. Boot defaults were not changed.

- Version: `ANC3`, `0x414e4333`.
- Bitstream SHA-256: `4c0f5c878493ce085f76c46df6ffdc7f9413c6b2a1fafe42c1649f6e11a4e792`.
- Matching on-board tool: `/home/ubuntu/kr260_anc3/test/kr260_anc_tool`.
- Registers `/dev/uio5`, DMA `/dev/uio4`; rediscover after reload.
- Tool compiled on aarch64 with `-O2 -Wall -Wextra -Werror`.

Deployment verified the staged and installed binary hashes, version, selftest,
clock lock and a 513-frame DDR recording. `deployment.json` records the result.
The host package manifest describes the predeployment build; this directory is
the authoritative record that the image was subsequently loaded and tested.

## Hardware results

| Check | Result |
|---|---|
| FxLMS Phase4 | 48,000 output and error samples each; zero mismatches versus MATLAB |
| Phase4 synthetic digital attenuation | 14.17 dB, matching the reference (not an acoustic result) |
| Reference short capture | 168,000 frames; 24,002 exact controller transactions |
| Reference 30-second capture | 720,000 frames; 576,010 exact controller transactions |
| Reference integer-model replay | Zero mismatches across all 600,012 transactions; latency always 532 cycles |
| FxLMS short capture | 168,000 frames; 24,004 transactions, zero integer-oracle mismatches; latency 1052 cycles |
| Engine short capture | 168,000 frames; valid markers, no guard trip |
| Engine 30-second capture | 720,000 frames; valid markers, no guard trip |

All five live captures passed capture, marker and transport validation. DAC
samples were identically zero; final status had no live faults, FIFO overflow,
underflow or capture drops. Reference and FxLMS replay used exact synchronized
controller inputs and outputs, without inferred time alignment. Raw data,
markers, decoded transactions and model reports are retained here.

All physical captures used zero speaker output gain, reference input gain 1 and
error input gain 0.5. Reference captures loaded the existing full FIR with its
silent manifest. FxLMS/engine used the synthetic Phase4 SHAT for digital/transport
checks, not a fresh acoustic calibration. At zero output gain the engine scales
its effective SHAT to zero: engine captures verify execution, markers, guard
status and transport, not nonzero adaptive convergence. Reference-only and
FxLMS internal outputs were nonzero and checked against their integer models.
No new acoustic attenuation result is claimed.

## Reproduction and final state

`deploy_board.py` uploads the separate bundle, compiles the tool, switches apps
and performs smoke tests. `validate_board.py` runs Phase4 and five muted
captures, validates the synchronized streams, and explicitly mutes in `finally`.
`replay_reference.m` compares reference captures against the existing MATLAB
integer MEX oracle. FxLMS replay uses:

```sh
gcc -O2 -Wall -Wextra -o /tmp/anc3_fxlms_replay lab/scripts/host_scripts/fxlms_replay_q23.c
/tmp/anc3_fxlms_replay matlab/matlab_out_bittrue_fixed_v2_24k/shat_final_q23_hex.txt lab/results/2026-11-17_anc3_board/fxlms_short_decoded/transactions.txt lab/results/2026-11-17_anc3_board/fxlms
/home/harry/bin/matlab -batch "run('/data/fxlms/lab/results/2026-11-17_anc3_board/replay_reference.m')"
```

ANC3 remains loaded. Test processes have finished, output gain is zero and mute
is asserted. Host playback was not started. Results have not been committed.
