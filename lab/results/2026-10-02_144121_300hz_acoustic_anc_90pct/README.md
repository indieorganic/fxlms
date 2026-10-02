# 300 Hz ANC retest after reboot — 2026-10-02

Rebooted 192.168.1.138 and verified a changed boot ID; reloaded the same REC2 image (SHA-256 6d57a94b8dabd7705212740bdc2f1d1761bb33253d73737ce60f32c605666858). Matching on-board tool compiled; selftest, clock check and 513-frame record passed. Reboot/load evidence: ../2026-10-02_143740_reboot_anc_retry.

Fresh identification passed. Repeated host 300 Hz at 6% PCM peak, identification output +0.9, live output -0.9, and microphone input gains 0.5 each. Recorded 3 seconds off, 12 seconds ANC, 3 seconds off: 432000 frames with continuous markers 72003..360010. No live faults or recording overflow in this trial. Both microphone WAVs retrieved; host playback stopped and board audio disabled by cleanup.

Late ANC error tone increased 1.23 dB versus initial off, and total RMS increased 1.18 dB. Final off tone differed from initial off by only +0.07 dB; late ANC was 1.16 dB louder than final off. With stable selected tone baselines, this run shows slight noise amplification rather than cancellation at 300 Hz. The post-reboot run did not reproduce live_faults=0x4, but a single successful run does not prove the intermittent timeout fixed. Exact clipping counts, amplitudes and windows are in summary.json.
