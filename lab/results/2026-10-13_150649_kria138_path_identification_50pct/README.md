# Path identification on kria (.138)

Repeated with the drain image, a 20-second internal probe at 50% digital output gain, and 0.5 reference/error input gains. Recorded 3-second baselines before and after the probe. Host output was muted for the procedure and its previous mute state restored afterward.

ID_RECORD_PASS: 479984 identification updates and 624000 recorded frames. See `after.log` for final hardware status and `validation.json` for recording checks.

Raw recording peaks: ref_mic 15.26% FS; err_mic 12.23% FS. Clipped samples: reference 0, error 0.

The new path is `id_1_shat.hex` (750 taps, 750 nonzero). `id_1_left.wav` is ref_mic; `id_1_right.wav` is err_mic. All were retrieved from the board. Successful acquisition and identification completion do not independently establish path-model accuracy or acoustic ANC attenuation.
