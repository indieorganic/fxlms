# Phase 5 synthetic ANC WAV capture

`phase5_synthetic_wav` is the FPGA listener for deterministic synthetic ANC
patterns. It uses the Phase 4 digital closed-loop DMA route already used by
`phase4_closed_loop_test`: software supplies `x[n]` and the primary
disturbance `d[n]`, while the FPGA computes the controller output and returns
the residual `e[n]` after its digital secondary plant. This makes the result
repeatable and does not require an I2S codec or an analogue loopback.

For every row in a manifest the program writes two mono PCM WAV files:

* `<name>_before.wav` contains `d[n]`, the disturbance before cancellation.
* `<name>_after.wav` contains `e[n]`, the residual after cancellation.

The default output is 16-bit PCM at 24 kHz. Use `-B 24` to preserve the full
Q1.23 sample word. The 24-bit files are little-endian PCM and can be opened by
common audio tools such as `sox`, Audacity, or MATLAB.

The manifest is a CSV file with one row per pattern (comments and blank rows
are ignored):

```
# name,x_vector,d_vector
white,sim/phase5_results/full/vectors/x_q23_int.txt,sim/phase5_results/full/vectors/d_q23_int.txt
```

Run on the target FPGA after loading the Phase 5 bitstream:

```
cd /opt/fxlms/sw
./phase5_synthetic_wav \
  -m patterns.csv \
  -k shat_final_q23_hex.txt \
  -p s_true_q23_int.txt \
  -o wav_out -r 24000 -B 16
```

The UIO defaults match the existing Phase 4 utility (`/dev/uio2`, `/dev/uio0`,
`/dev/uio1`, and `/sys/class/uio/uio1/maps/map0`); `-c`, `-u`, `-b`, and `-s`
override them when the device-tree numbering differs. `-n` limits the number
of frames and `-t` sets the per-DMA timeout in milliseconds.

The tool resets the core between patterns, loads the identified `shat` and
digital-plant coefficients once, streams 64-bit `{d[23:0],x[23:0]}` frames,
and writes the WAV pair only after all residual samples have been captured.
Consequently each pair has identical length and sample rate, which allows a
direct before/after listening comparison.
