# Objective-1 small-mu test

Test mu 256, 512, 1024, 2048 sequentially. Keep host 75%, TCAR filtered 180–1000 Hz at 6% peak, input gains 0.5/0.5, output +0.015625, limiter 65536, external DAC guard 58982 and physical error guards unchanged. Reuse the same-day SHAT and truthful identification metadata +0.03125 / 0.5. Verify separately named objective-1 app and installed bitstream hash before starting.

Every trial uses a separate matched 30-second OFF playback and 30-second capture with 24 seconds ANC; score final 8 seconds. Zero weights at start. Proceed only after validity, clipping, protection and saturation/clamp/limiter checks pass. Conservatively stop on any nonzero internal saturation or weight-clamp count, not merely sustained activity. Stop on >3 dB total error growth. Restore objective 0 afterward, including failures. Do not build objective 2 automatically. No output gain or guard increase.

Offline pre-guard signal-scale inspection is floating point, omits normalization/quantization/closed-loop effects, and cannot predict hardware stability. Retain it as diagnostic evidence only.
