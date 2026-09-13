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
./i2s_wav_tool record -o microphone.wav -n 240000 -B 16
```

Every captured frame already carries both microphone channels together
(RX left/reference and RX right/error), so a single `record` pass always
writes both out as separate mono WAV files, named by inserting a suffix
before the output path's extension: `microphone_ref.wav` (RX
left/reference) and `microphone_err.wav` (RX right/error). This is
deliberate -- running `record` twice, once per channel, would not capture
the two microphones simultaneously: each invocation resets the core and
streams its own fresh window of frames, so the two files would come from
different, non-overlapping stretches of audio (or, run concurrently,
would race on the same UIO/DMA registers). `-n` is the exact number of
stereo I2S frames for both files. `-B 24` preserves the full Q1.23 sample
word; 16-bit output is convenient for normal listening. Recording selects
the raw RX tap, keeps the DAC muted, and writes the WAVs only after all
requested frames have been received.

The default UIO paths are `/dev/uio5` for control, `/dev/uio4` for AXI DMA,
`/dev/uio6` for the reserved buffer, and
`/sys/class/uio/uio6/maps/map0` for its physical address. Override them with
`-c`, `-u`, `-b`, and `-s` when device-tree numbering differs. `-t` changes the
per-DMA timeout in milliseconds.

The playback route is `MODE=3`. It accepts one 64-bit DMA beat per stereo
frame using two 32-bit slots, with left in bits `[23:0]` and right in bits
`[55:32]` (the upper byte of each slot is zero). The recorder uses
`MODE=2` and the `RECORD_SOURCE` control at `0x78` to select the raw `{right,
left}` RX frame instead of the legacy `{e,y}` ANC diagnostic tap.

For a live cable or codec loopback check, duplicate either RX microphone
channel to both TX channels without using DMA:

```sh
./i2s_wav_tool loopback -S ref -n 30
./i2s_wav_tool loopback -S err -n 30
./i2s_wav_tool loopback -S ref -n 30 -v 8
```

Loopback uses `MODE=3` with `LOOPBACK_CTRL` at `0x7c`; while enabled it blocks
the WAV playback DMA consumer, selects the requested RX channel, and drives
both I2S TX channels with that sample. The optional `-v` argument writes the
4-bit `LOOPBACK_VOLUME` register at `0x80`: `0` mutes the loopback, `15` is
unity gain, and values between them attenuate the signed 24-bit sample by
`volume/15`. The default is `15`.
