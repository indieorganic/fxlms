# TCAR anc-engine mu tuning

Reuse today's fresh SHAT from ../2026-10-15_tcar_three_core/calibration/error_shat.hex; no physical setup change reported since that identification. Preserve identification gains +0.03125 / 0.5, live gains +0.015625 and 0.5 / 0.5, limiter 65536 and DAC guard 58982. Host 75%; filtered TCAR 6% digital peak.

Screen mu 24576, 8192, 32767, 4096, 16384 in this fixed mixed order. Each run begins from zero controller weights and uses 24 seconds ANC plus 3-second before/after captures and a separate matched 30-second OFF replay. Primary score: error 180–1000 Hz reduction over final 8 seconds, not early-versus-late source levels. Report 180–300 Hz, total RMS, high-frequency growth and reference changes separately. Select the best valid setting with high-frequency growth <=1 dB; do not select an invalid capture.

Then compare the selected setting against 24576 in reversed-order repetitions using a held-out TCAR excerpt (45–90 seconds). Keep the same source scaling as the original prepared excerpt. Require reproducible improvement over default before recommending a new setting; otherwise retain 24576. No increase to gains or protection limits. Stop on clipping, guard trips, invalid transport, or >3 dB overall error growth. Hardware and playback must finish muted/stopped.
