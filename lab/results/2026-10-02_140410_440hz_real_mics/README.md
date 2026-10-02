# 440 Hz microphone gain check — 2026-10-02

Played a 30-second host 440 Hz tone at 6% PCM peak and captured 720000 raw samples per microphone at 24 kHz / 24 bit on 192.168.1.138 using REC2. ANC was disabled. Host sink/stream settings matched the previous 440 Hz test; physical gain and position changes were not measured. Playback stopped at completion; both WAVs were retrieved to host.

| Channel | Raw peak | Raw RMS | Clipped samples |
|---|---:|---:|---:|
| ref_mic | -29.99 dBFS | -48.50 dBFS | 0 |
| err_mic | -25.93 dBFS | -40.80 dBFS | 0 |

No record overflow, DMA error, or live fault occurred. Both channels now have ample headroom with the host speaker alone. Reference pickup is particularly weak; do not lower its gain further. Check its placement near the noise speaker and preamp settings before identifying/running ANC. More analog gain can improve ADC utilization but does not improve acoustic signal-to-noise ratio. Recheck raw peaks with both speakers and reidentify after any gain/position change.

The 26 one-second steady windows (2–28 s) in summary.json provide tone measurements less sensitive to independent host/ADC clock drift than the single 20-second projection. Reduced level compared with yesterday is an observation, not proof of a specific preamp gain change. This test does not establish combined-source headroom or secondary-path identification quality.
