# Replacement speaker: no valid delay measurement

Three 20-second identification captures completed with zero reported live
faults and record overflow. Each saved 624000 synchronized stereo frames.
The left ADC electrical reference contains a strong probe (approximately
-21.54 dBFS RMS during identification); neither ADC clipped.

The right error microphone has no repeatable probe-related response. MATLAB
held-out prediction correlation is near zero. Searching delays across ±1 s
gives inconsistent noise peaks (204 ms, 695 ms, and -32 ms), with held-out
correlations below 0.02 in magnitude. These peaks are **not speaker delay
estimates**. The initial quick search's one-sample peak is also invalid.

The user subsequently confirmed that the replacement speaker is silent.
Consequently this experiment cannot establish whether its delay is shorter
than the previous speaker's approximately 72.1 ms. No shat was accepted and
no ANC test was run. Host audio was restored after testing.

Check speaker power, input selection, cable, and volume. A passive replacement
requires a power amplifier; the DAC line-level output is not a speaker drive.
Once the speaker audibly reproduces the probe, repeat the synchronized test
with the DAC reference still on left ADC and err_mic on right ADC.

Files: `id_N_left.wav`, `id_N_right.wav`, saved hardware `id_N_shat.hex`,
`wav_validation.json`, `session.log`, and `matlab_identification/` contain the
measurements. MATLAB scripts are `analyze_identification_record.m` and
`investigate_identification_delay.m`. Their numerical peak outputs must be
interpreted with the failed held-out validation above.

A short follow-up 300/440 Hz playback/capture was also initiated in
`../2026-10-02_160603_new_speaker_tone_check/` to check audibility. The user's
confirmation of silence resolves why the acoustic measurement was invalid.
