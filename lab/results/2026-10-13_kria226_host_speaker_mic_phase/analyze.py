"""Measure synchronized 440 Hz level and relative phase at both ADC inputs."""
import json
import wave
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

OUT = Path(__file__).resolve().parent
FS = 24000
HZ = 440
STEADY_SECONDS = list(range(1, 9))


def read(path):
    with wave.open(str(path), "rb") as w:
        assert w.getnchannels() == 1 and w.getsampwidth() == 3
        assert w.getframerate() == FS and w.getnframes() == 12 * FS
        a = np.frombuffer(w.readframes(w.getnframes()), np.uint8)
    a = a.reshape(-1, 3).astype(np.int32)
    v = a[:, 0] | (a[:, 1] << 8) | (a[:, 2] << 16)
    return ((v ^ 0x800000) - 0x800000).astype(np.float64) / 8388608


ref = read(OUT / "ref_mic.wav")
err = read(OUT / "err_mic.wav")
z = np.exp(-2j * np.pi * HZ * np.arange(FS) / FS)
windows = []
for sec in range(12):
    x = ref[sec * FS:(sec + 1) * FS]
    e = err[sec * FS:(sec + 1) * FS]
    xr = 2 * np.mean(x * z)
    er = 2 * np.mean(e * z)
    windows.append({
        "second": sec,
        "reference_tone_peak_fs": float(abs(xr)),
        "error_tone_peak_fs": float(abs(er)),
        "error_over_reference_db": float(20 * np.log10(abs(er / xr))),
        "error_minus_reference_phase_deg": float(np.angle(er / xr, deg=True)),
        "reference_raw_peak_fs": float(np.max(abs(x))),
        "error_raw_peak_fs": float(np.max(abs(e))),
    })

selected = [windows[i] for i in STEADY_SECONDS]
ratios = np.array([w["error_over_reference_db"] for w in selected])
phases = np.array([w["error_minus_reference_phase_deg"] for w in selected])
ref_amps = np.array([w["reference_tone_peak_fs"] for w in selected])
err_amps = np.array([w["error_tone_peak_fs"] for w in selected])
report = {
    "board": "192.168.2.226",
    "sample_rate_hz": FS,
    "tone_hz": HZ,
    "steady_windows_seconds": STEADY_SECONDS,
    "phase_convention": "arg(error / reference) of complex positive-frequency 440 Hz projections; negative means error lags reference modulo one tone period",
    "windows": windows,
    "steady": {
        "reference_tone_peak_fs_mean": float(np.mean(ref_amps)),
        "error_tone_peak_fs_mean": float(np.mean(err_amps)),
        "error_over_reference_tone_db_mean": float(np.mean(ratios)),
        "error_over_reference_tone_db_sd": float(np.std(ratios, ddof=1)),
        "error_minus_reference_phase_deg_mean": float(np.angle(np.mean(np.exp(1j * np.deg2rad(phases))), deg=True)),
        "error_minus_reference_phase_deg_sd": float(np.std(phases, ddof=1)),
        "phase_equivalent_lag_ms_modulo_period": float(-np.mean(phases) / 360 / HZ * 1000),
        "tone_period_ms": float(1000 / HZ),
        "reference_raw_peak_fs": float(np.max(abs(ref[FS:9 * FS]))),
        "error_raw_peak_fs": float(np.max(abs(err[FS:9 * FS]))),
        "reference_raw_rms_fs": float(np.sqrt(np.mean(ref[FS:9 * FS] ** 2))),
        "error_raw_rms_fs": float(np.sqrt(np.mean(err[FS:9 * FS] ** 2))),
        "reference_clipped_samples": int(np.count_nonzero(
            (ref >= 8388607 / 8388608) | (ref <= -1))),
        "error_clipped_samples": int(np.count_nonzero(
            (err >= 8388607 / 8388608) | (err <= -1))),
    },
}
(OUT / "analysis.json").write_text(json.dumps(report, indent=2) + "\n")

fig, axes = plt.subplots(2, 1, figsize=(9, 7), constrained_layout=True)
start = 4 * FS
length = int(0.025 * FS)
t = np.arange(length) / FS * 1000
axes[0].plot(t, ref[start:start + length], label="Reference ADC")
axes[0].plot(t, err[start:start + length], label="Error ADC")
axes[0].set(xlabel="Time within 4 s window (ms)", ylabel="Raw ADC (full scale)",
            title="Synchronized microphone samples at 440 Hz")
axes[0].grid(True)
axes[0].legend()
axes[1].plot(STEADY_SECONDS, ratios, "o-", label="Error / reference tone (dB)")
axes[1].set(xlabel="Capture second", ylabel="Relative tone level (dB)")
axes[1].grid(True)
other = axes[1].twinx()
other.plot(STEADY_SECONDS, phases, "s--", color="tab:red", label="Error minus reference phase")
other.set_ylabel("Relative phase (degrees)")
fig.savefig(OUT / "host_mic_level_phase.png", dpi=160)
print(json.dumps(report["steady"], indent=2))
