# 440 Hz host-speaker microphone capture

Board: `kria` at `192.168.2.226`, running `kr260_axil_dma_drain`. After a
physical power cycle, a 256-frame DMA recording probe initially failed, then
passed after unloading and reloading the same FPGA app. The existing 4 MiB
`u-dma-buf` module was loaded after boot.

The host played a 30-second 440 Hz sine wave through its analog speaker output
at 6% PCM peak and unity playback stream volume. ANC was disabled. The board
recorded 720,000 raw ADC frames per channel at 24 kHz, 24-bit: left is
`ref_mic.wav` and right is `err_mic.wav`. Host playback and board capture
were started independently and are not sample synchronized.

| Channel | Peak (FS) | RMS (dBFS) | 440 Hz amplitude (FS, 5–25 s) | Clipped samples |
|---|---:|---:|---:|---:|
| Left / reference | 0.1383 | -26.27 | 0.0554 | 0 |
| Right / error | 0.1392 | -26.27 | 0.0554 | 0 |

The two one-second waveforms at 5–6 s had correlation 0.9999983, though no
sample values were exactly equal. Their similarity should be checked against
the physical microphone placement and wiring before using this capture to
infer an acoustic path. The status after recording showed zero live faults,
recording overflow, and capture drops; the audio clock was locked.

`summary.json` contains channel measurements and timing metadata.
`run_capture.py`, `host_440hz.wav`, `host_sink.txt`, and the command logs
provide the reproduction record. The earlier failed attempts from this
session are in the sibling `2026-10-13_203018_kria235_440hz_host_mics` and
`2026-10-13_203155_kria235_440hz_host_mics` directories.
