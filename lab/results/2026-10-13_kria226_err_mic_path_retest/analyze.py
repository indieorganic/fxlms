"""Analyze the independent speaker probe and repeated KR260 shat captures."""
import json
import wave
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

OUT = Path(__file__).resolve().parent
FS = 24000
FREQS = [200, 300, 440, 500, 600, 700, 800, 1000]


def read_wav(path):
    with wave.open(str(path), "rb") as w:
        assert w.getframerate() == FS and w.getsampwidth() == 3
        raw = np.frombuffer(w.readframes(w.getnframes()), np.uint8)
        a = raw.reshape(-1, 3).astype(np.int32)
        v = a[:, 0] | (a[:, 1] << 8) | (a[:, 2] << 16)
        v = (v ^ 0x800000) - 0x800000
        assert w.getnchannels() == 1
        return v.astype(np.float64) / 8388608


def tone_amplitude(samples, hz):
    n = np.arange(len(samples))
    z = 2 * np.mean(samples * np.exp(-2j * np.pi * hz * n / FS))
    return float(abs(z))


def stats(samples):
    return {
        "peak_fs": float(np.max(abs(samples))),
        "rms_fs": float(np.sqrt(np.mean(samples**2))),
        "clipped_samples": int(np.count_nonzero((samples >= 8388607 / 8388608) |
                                                  (samples <= -1.0))),
    }


def shat(path):
    x = np.array([int(line, 16) for line in path.read_text().splitlines()], np.int32)
    x = np.where(x >= 1 << 23, x - (1 << 24), x)
    return x.astype(np.float64) / 8388608


report = {"probe": {}, "identifications": {}, "comparison": {}}
background = {side: stats(read_wav(OUT / ("background_" + side + ".wav")))
              for side in ("left", "right")}
report["background"] = background
channels = {side: read_wav(OUT / ("speaker_path_" + side + ".wav"))
            for side in ("left", "right")}
for side, samples in channels.items():
    report["probe"][side] = {"whole_capture": stats(samples), "tones": {}}
    silence = samples[int(0.2 * FS):int(0.8 * FS)]
    for i, hz in enumerate(FREQS):
        # Probe starts after one second of silence. Exclude 200 ms around
        # each transition; ADC/DAC timing is not calibrated for phase.
        segment = samples[int((i + 1.2) * FS):int((i + 1.8) * FS)]
        amp = tone_amplitude(segment, hz)
        ambient = tone_amplitude(silence, hz)
        report["probe"][side]["tones"][str(hz)] = {
            "raw_mic_amplitude_fs": amp,
            "silence_amplitude_fs": ambient,
            "raw_dac_to_mic_gain": amp / 0.0625,
            "equivalent_id_to_scaled_err_gain": amp / 0.0625 * 0.25 * 0.5,
            "tone_to_silence_db": float(20 * np.log10(amp / max(ambient, 1e-12))),
            "window": stats(segment),
        }

coefficients = []
for i in range(1, 4):
    name = "id_" + str(i)
    coeff = shat(OUT / (name + "_shat.hex"))
    coefficients.append(coeff)
    item = {"taps": len(coeff), "max_abs_tap": float(np.max(abs(coeff))),
            "saturated_taps": int(np.count_nonzero(abs(coeff) >= 8388607 / 8388608)),
            "response_magnitude": {}}
    for side in ("left", "right"):
        samples = read_wav(OUT / (name + "_" + side + ".wav"))
        item[side] = {
            "whole_capture": stats(samples),
            "identification_window": stats(samples[3 * FS:23 * FS]),
        }
    for hz in FREQS:
        response = np.dot(coeff, np.exp(-2j * np.pi * hz * np.arange(len(coeff)) / FS))
        item["response_magnitude"][str(hz)] = float(abs(response))
    report["identifications"][name] = item

report["comparison"]["pairwise_tap_correlation"] = {
    f"id_{i+1}_id_{j+1}": float(np.corrcoef(coefficients[i], coefficients[j])[0, 1])
    for i in range(3) for j in range(i + 1, 3)
}
for hz in FREQS:
    measured = report["probe"]["right"]["tones"][str(hz)]["equivalent_id_to_scaled_err_gain"]
    estimated = np.array([
        report["identifications"]["id_" + str(i)]["response_magnitude"][str(hz)]
        for i in range(1, 4)
    ])
    report["comparison"][str(hz)] = {
        "measured_effective_gain": measured,
        "shat_median_magnitude": float(np.median(estimated)),
        "shat_min_magnitude": float(np.min(estimated)),
        "shat_max_magnitude": float(np.max(estimated)),
        "measured_over_shat_median_db": float(20 * np.log10(measured / np.median(estimated))),
    }

(OUT / "analysis.json").write_text(json.dumps(report, indent=2) + "\n")

freq = np.array(FREQS)
measured = np.array([report["comparison"][str(hz)]["measured_effective_gain"] for hz in FREQS])
fig, axes = plt.subplots(2, 1, figsize=(9, 7), sharex=True, constrained_layout=True)
axes[0].plot(freq, measured, "ko-", label="Independent speaker to scaled error")
for i in range(1, 4):
    magnitudes = [report["identifications"][f"id_{i}"]["response_magnitude"][str(hz)]
                  for hz in FREQS]
    axes[0].plot(freq, magnitudes, "o--", label=f"Hardware shat {i}")
axes[0].set_ylabel("Equivalent path magnitude")
axes[0].grid(True)
axes[0].legend()
axes[1].plot(freq, [report["comparison"][str(hz)]["measured_over_shat_median_db"]
                    for hz in FREQS], "o-")
axes[1].axhline(0, color="gray", linewidth=1)
axes[1].set_xlabel("Frequency (Hz)")
axes[1].set_ylabel("Measured / median shat (dB)")
axes[1].grid(True)
fig.savefig(OUT / "path_magnitude_comparison.png", dpi=160)
print(json.dumps({"background": background, "comparison": report["comparison"],
                  "id_peaks": {name: {
                      side: item[side]["identification_window"]["peak_fs"]
                      for side in ("left", "right")}
                      for name, item in report["identifications"].items()}},
                 indent=2))
