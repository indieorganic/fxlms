# 440 Hz microphone capture attempt: missing DMA buffer

The host played a 440 Hz test tone while the board was reachable at
`192.168.2.235`. The board selftest passed, but recording stopped before the
first frame with `dma/udmabuf open: No such file or directory`. The `u-dma-buf`
module had not been loaded after boot. No microphone WAVs were captured.

`host_440hz.wav` is the host playback stimulus. `run_capture.py`,
`host_sink.txt`, and the command logs document this attempt. The later
successful capture is in `../2026-10-13_204336_kria226_440hz_host_mics/`.
