# 500 Hz ANC test at 75% output — 192.168.1.138

Raised digital ANC output magnitude from 50% to 75% (Q1.23 -6291456,
reversed sign retained). Host tone stayed at 500 Hz, 6% PCM peak and 100%
sink/stream volume. Reference/error digital input gains stayed at 0.5.

Fresh 20-second identification at +75% passed: 480006 iterations,
DAC peak 786432, zero live faults or recording overflow. Saved path/capture:
`../2026-10-05_144633_kria138_500hz_anc_75pct_preparation/`.
The error identification capture passed the no-clipping gate, and both channels
passed the host-tone preflight without clipping.

Requested recording: 3 seconds off, 12 seconds ANC, 3 seconds off.
The test failed with `live_faults=0x4 audio_status=0x1`; clock lock remained
present and recording overflow was zero. No ANC WAV files were written because
the tool rejects this faulted capture. There is no valid attenuation result.
The later status has faults=0 after cleanup, which does not invalidate the
fault logged during the test. Host playback stopped and board cleanup muted
and disabled audio. This is a test gain setting, not a persistent boot change.
