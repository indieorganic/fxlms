# Hardware/MATLAB difference investigation — 2026-10-01

## Finding

The dominant difference in the previous simulation is its assumption that the saved controller secondary-path estimate (`shat`) is also the true acoustic plant. At 440 Hz, shat predicts an effective gain of 0.5671. An independent I2S TX speaker measurement gives approximately 0.0501–0.0599 at the same effective gain convention. The estimate is roughly 9.5–11.3 times larger (about 20 dB). Keep the distinction between coefficients used by the adaptive controller and the physical speaker/mic response.

| Result | Late error tone reduction |
|---|---:|
| Hardware recording | 2.66 dB |
| Original model, physical plant = shat | 46.36 dB |
| Closed-loop model, measured physical gain, original controller shat | 3.41 dB |
| Recorded-input replay, measured physical gain | 2.73 dB |

The independent model result is now within 0.75 dB of hardware. The measured-input replay is within 0.07 dB, but is a consistency test because it uses measured error. Only physical plant amplitude was changed, using a separately measured gain; controller shat was not rescaled. This supports a secondary-path estimate/physical-path mismatch as the main explanation. The cause of the inaccurate estimate (identification quality, changing acoustics/gain, etc.) is not established.

## RTL arithmetic check

Verilator 5.042 simulated the actual `anc_fxlms_24k_bram` RTL with the saved 750 coefficients and all 287850 scaled x/e sample pairs from the ANC interval. Every output matched the MATLAB recorded-input controller replay exactly: **0 mismatches**. Maximum accepted-sample processing time was 2628 cycles. This isolates the core arithmetic; it does not compare captured board DAC samples, prove wrapper alignment, or test real-time clock/CDC behavior. Xcelium was unavailable on this host.

Sources: replay_core.cpp, replay_vectors.bin (little-endian int32 triples x/e/expected-y), shat.bin, rtl_replay.log, rtl_build.log, source_sha256.json. Build/run from the repository root:

```bash
verilator --cc --exe --build -j 2 -Wno-fatal --top-module anc_fxlms_24k_bram --Mdir /tmp/fxlms_recorded_core_replay rtl/anc_fxlms_24k_bram.sv rtl/nlms_gain_div_q23.sv rtl/udiv64_seq.sv /data/github/fxlms/lab/results/2026-10-01_154021_440hz_acoustic_anc_rec2/difference_investigation/replay_core.cpp
/tmp/fxlms_recorded_core_replay/Vanc_fxlms_24k_bram lab/results/2026-10-01_154021_440hz_acoustic_anc_rec2/difference_investigation
```

## Independent physical-path measurement

With host noise off and ANC disabled, played I2S TX stereo 440 Hz at 0.0625 full-scale peak: 2 s silence, 4 s tone, 2 s silence; raw microphones recorded for 8.3 s. The 3–4 s and 4–5 s windows had right-mic tone amplitudes 0.02993 and 0.02503, yielding raw DAC-to-ADC gains 0.47885 and 0.40048. Multiplying by the original identification DAC gain (0.25) and error input gain (0.5) gives effective gains 0.05986 and 0.05006. Raw WAV recording bypasses input gain, as does WAV playback bypassing the ANC output gain stage. No recording overflow or clipping occurred. Board audio was disabled by command cleanup.

The measurement is approximate: background 440 Hz amplitudes were 0.00534 before and 0.00703 after, phase was not calibrated, and the sticky WAV playback-underflow flag was set. That flag was also seen in earlier playback validation; its timing was not captured, so this is supporting gain evidence, not a precision transfer-function measurement. Quarter-second tone fits are saved in path_tone_windows.json. These limitations do not support claiming the full complex plant is known.

An initial download used the wrong `.wav` suffix; the tool actually wrote extensionless `path_left`/`path_right`. retrieve_path.py retrieved the existing completed recording without rerunning playback. Both session logs are retained. measure_path.py now uses the reported filenames.

## Other checked differences

- MATLAB/RTL both use PATH_LEN=750, CTRL_LEN=1050, MU=280 and Q1.23 per-product/output/coefficient saturation; ADC input gain is Q16.16 0.5.
- Reversed output -0.25 versus identification +0.25 was already represented by subtracting the effective response. Double-applying either identification/output gain would be wrong.
- Captured frequency is 439.9836 Hz; correcting the projection changes 2.6593 dB to 2.6586 dB, negligible.
- Adding 0–8 samples delay with the original plant gain leaves 8.61–10.48 dB replay magnitude error; a small delay adjustment alone does not explain the difference.
- Hardware has broadband room/sensor noise and six clipped error samples; the ideal narrowband model does not represent these. Overall recorded RMS still increases 0.17 dB.
- Identification submits a probe immediately upon ADC acceptance, while ANC submits y after its dot product. Physical output scheduling can therefore differ; no claim is made that the model's one-sample delay is exact.

MATLAB entry points: `investigate_acoustic_anc_difference(capture_dir)` exports the vectors and tests delays; `compare_measured_acoustic_path(capture_dir)` uses the independently measured gain. Results are in path_comparison.json, corrected_plant_comparison.json, corrected_plant.mat and measured_gain_comparison.png.

The next step is a higher-SNR, repeated secondary-path identification validated against an independent response measurement; synchronized DAC/ADC logging is needed to separate remaining phase/timing effects. Do not simply multiply the hardware coefficients by 0.1 based on this one-frequency experiment.
