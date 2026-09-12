# I2S WAV playback and fixed-length capture

`i2s_wav_tool` provides the target-side audio file interface for the Phase 5
FPGA image. It uses the reserved DDR window and AXI DMA UIO devices already
used by the other Phase 5 utilities.

The hardware clock is fixed at 24 kHz, so input WAV files must be PCM RIFF/WAVE
at 24 kHz and 16 or 24 bits. Mono playback is duplicated to left and right;
stereo playback preserves both channels. Samples cross into the audio clock
domain through a small FIFO and are serialized by the FPGA I2S TX block.

Play a file with:

```sh
./i2s_wav_tool play -i tone.wav
```

Capture a fixed number of frames from the I2S RX pins with:

```sh
./i2s_wav_tool record -o microphone.wav -n 240000 -C 0 -B 16
```

`-n` is the exact number of stereo I2S frames. `-C 0` records the RX left /
reference channel and `-C 1` records the RX right / error channel. `-B 24`
preserves the full Q1.23 sample word; 16-bit output is convenient for normal
listening. Recording selects the raw RX tap, keeps the DAC muted, and writes
the WAV only after all requested frames have been received.

The default UIO paths are `/dev/uio2` for control, `/dev/uio0` for AXI DMA,
`/dev/uio1` for the reserved buffer, and
`/sys/class/uio/uio1/maps/map0` for its physical address. Override them with
`-c`, `-u`, `-b`, and `-s` when device-tree numbering differs. `-t` changes the
per-DMA timeout in milliseconds.

The playback route is `MODE=3`. It accepts one 64-bit DMA beat per stereo
frame, with left in bits `[23:0]` and right in bits `[47:24]`. The recorder uses
`MODE=2` and the `RECORD_SOURCE` control at `0x78` to select the raw `{right,
left}` RX frame instead of the legacy `{e,y}` ANC diagnostic tap.
