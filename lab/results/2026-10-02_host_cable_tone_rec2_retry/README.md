# Host-only REC2 rerun: input path not verified

This was a fresh retry after the first attempt's `live_faults=0x4`.
Board identification and `live-record` both completed without a reported
fault, and the board wrote 18 seconds of raw ADC WAVs with ANC markers.

The recorded ADC channels do not contain the intended host 300 Hz input.
Their before-ANC 300 Hz amplitudes are only about `1.4e-6` full scale
on both channels, while broadband peaks reach about `0.03` full scale.
The two channels have correlation about `0.9999`. Therefore the
`summary.txt` ratio of 4.523 dB compares near-noise-floor tone values;
it is **not an ANC attenuation result**. The previous successful cable
test had 300 Hz baselines near 0.029 reference and 0.012 error full scale.

Before another host-only test, confirm the host stereo output is cabled
to the board I2S RX left/right inputs and the board I2S TX is cabled to
the selected host audio input. Check the two recorded 300 Hz baselines
before interpreting an ANC-on result. The current physical connection
may reflect the intervening acoustic microphone/speaker tests.
