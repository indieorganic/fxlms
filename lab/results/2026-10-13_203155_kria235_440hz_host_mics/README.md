# 440 Hz microphone capture attempt: DMA did not start

The host played a 440 Hz test tone while the board was reachable at
`192.168.2.235`. After loading `u-dma-buf`, the board selftest passed, but
recording stopped at frame 0 with `record DMA failed at frame 0`. No
microphone WAVs were captured.

`host_440hz.wav` is the host playback stimulus. `run_capture.py`,
`host_sink.txt`, and the command logs document this attempt. A later board
power cycle and FPGA app reload preceded the successful capture in
`../2026-10-13_204336_kria226_440hz_host_mics/`.
