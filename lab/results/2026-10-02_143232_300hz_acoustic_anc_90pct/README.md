# 300 Hz ANC at 90% output: retry

Repeated at unchanged settings: host 300 Hz / 6% PCM peak, ANC output -0.9, ID output +0.9, microphone digital gains 0.5 each. Fresh identification passed, but live-record again failed with live_faults=0x4 and audio_status=0x1; recording overflow stayed zero. No microphone WAVs were written and no acoustic attenuation can be reported. Both attempts failed the same gate. Host playback was stopped and board audio disabled by cleanup. See trial.log and failure.json; the initial attempt is ../2026-10-02_143104_300hz_acoustic_anc_90pct.
