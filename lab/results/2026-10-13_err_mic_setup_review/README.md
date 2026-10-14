# Error-microphone setup review (2026-10-13)

## What was measured

This is an offline analysis of existing synchronized raw ADC captures. The
20-second active window from the 440 Hz host-speaker recording and the
20-second identification windows from two unclipped 0.25-gain runs were
compared. `analyze_err_setup.py` reproduces `analysis.json`.

| Capture | Left/right zero-lag correlation | Right-channel residual RMS after fitting scaled left | Left/right RMS ratio |
|---|---:|---:|---:|
| Host 440 Hz | 0.9999887 | 0.476% of right RMS | 1.00080 |
| First valid path ID | 0.9999938 | 0.353% | 1.00054 |
| Volume-adjusted path ID | 0.9999936 | 0.358% | 1.00055 |

The best correlation among lags -5 to +5 samples was at zero for all three
captures. The samples are not bit-identical. The estimated median magnitude
squared coherence across 200–1000 Hz during the two identification windows
is above 0.999998. The recordings establish that both ADC channels received
almost the same signal; they do not establish why. Possible causes include
close microphone placement, a common analog feed, or input wiring/mixer
routing. Physical wiring inspection and a one-microphone-at-a-time test are
needed before interpreting the left channel as an independent reference mic.

The two accepted 750-tap `shat` vectors have tap correlation 0.9527 and
relative L2 difference 0.3040. At 440 Hz, their magnitude responses are
0.8174 and 0.6003 (a 2.68 dB difference). The speaker volume was adjusted
between these runs, so this is not a same-configuration repeatability test.
The 50%-gain and intermediate 25%-gain runs clipped and were excluded.

## Live probe status at the time of this review

The planned independent speaker-to-error-mic measurement was not completed.
After a user-reported reboot, SSH at `192.168.2.226` worked and the UIO
devices were visible, but `u-dma-buf` was not loaded. A read-only
`kr260_anc_tool status -r /dev/uio6 -u /dev/uio5` hung; shortly afterward
the board stopped accepting SSH again. The same sequence had occurred just
before the reboot. The board later restarted. `xmutil unloadapp`, `xmutil
loadapp kr260_axil_dma_drain`, and loading the 4 MiB `u-dma-buf` module
succeeded, but a second status call still hung despite a six-second command
timeout. No playback, identification, or recording command was started in
this attempt. Do not infer a physical secondary-path gain or phase from
these files.

**Correction after the subsequent power cycle:** these status calls used
stale fixed arguments `-r /dev/uio6 -u /dev/uio5`. The actual mapping was
`uio4=dma`, `uio5=kr260_axil_regs`, `uio6=fabric`. Reading the wrong
device explains the hangs; they are not evidence of a defect in the intended
register bank. The correctly mapped status command and a new speaker-path
test passed. See `../2026-10-13_kria226_err_mic_path_retest/README.md`.

The later retest used the UIO mapping discovered from sysfs. The near-identical
channels documented above remain a valid observation about the older
recordings, but the new speaker probe found strong left/right separation.
