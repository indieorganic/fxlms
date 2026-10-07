# kria139 500 Hz ANC trial — 2026-10-05

Completed through Ethernet `10.42.0.3`. Wi-Fi `192.168.1.139` dropped during
identification; kernel logs showed rtl_usb control-request timeouts. The board
remained reachable over Ethernet. Host mute was restored and playback finished.

## Procedure

REC2 image, dynamic UIO discovery (registers uio5, DMA uio4), matching board tool.
An initial frame-zero recording DMA failure cleared after one REC2 unload/load;
513-frame and 72000-frame recordings then passed.
Fresh 20-second identification used +0.5 output and 0.5 input gains.
Identification capture/SHAT recovered over Ethernet from
`../2026-10-05_142911_kria139_500hz_anc_preparation/`: 624000 frames,
480011 ID iterations, nonzero probe, zero clipping, post-run zero faults/overflow.
The original SSH command exit code was lost with Wi-Fi; saved metadata and
post-run status were checked instead.

Host tone: 500 Hz, 6% full-scale PCM peak, unchanged 100% sink and stream volumes.
Live output: -0.5 (reversed sign), reference/error digital gains 0.5.
Capture: 3 seconds ANC-off, 12 seconds ANC-on, 3 seconds ANC-off, 24 kHz/24-bit.
Raw recordings: `ref_mic.wav` (left), `err_mic.wav` (right).
Exact frame markers and analysis windows are in `summary.json`.

## Result and limits

- Error-channel 500 Hz reduction: **3.85 dB**, late ANC-on versus initial baseline.
- Error-channel overall RMS reduction: **4.00 dB**.
- Final ANC-off tone was 0.84 dB above initial baseline.
- No ADC clipping in either channel, record overflow, capture drops, or live faults.
- Both ADC channels are nearly identical: full trial correlation **0.99999461**;
  identification correlation 0.99999133, including broadband probe/noise.
  Reference tone fell by the same 3.85 dB as the error tone. This warrants checking
  that left/right are separate microphone outputs rather than duplicated or
  mixed signals. The recording demonstrates a level reduction at the ADC inputs;
  it does not establish independent reference/error microphone behavior.

This is one acoustic trial, not a full acceptance result. No firmware or source
changes were made. Saved scripts, coefficients, WAVs, logs, and metadata reproduce
settings and analysis.
