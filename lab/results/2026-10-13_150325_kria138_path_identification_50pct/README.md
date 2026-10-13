# Path identification on kria (.138)

Completed 2026-10-13 with the drain image after DMA recovery. Used a 20-second internal probe at 50% digital output gain and 0.5 reference/error input gains, with 3-second baseline captures before and after. Host output was muted during the procedure and its previous mute state restored afterward.

ID_RECORD_PASS: 480067 identification updates, 624000 recorded frames, zero live faults, recording overflow, and capture drops. Both microphone recordings and all 750 SHAT taps were retrieved. All 750 coefficients are nonzero.

Raw recording peaks: reference 14.55% FS; error 9.14% FS. Clipped samples: reference 0, error 0.

`id_1_shat.hex` is the new identified path. `id_1_left.wav` is ref_mic and `id_1_right.wav` is err_mic. This confirms successful acquisition and identification completion, not acoustic ANC attenuation or independent path-model accuracy.
