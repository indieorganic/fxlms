"""Plot the measured single-tone sweep and export a compact CSV summary."""

import csv
import json
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Patch
import numpy as np


out = Path(__file__).resolve().parent
trials = json.loads((out / "summary.json").read_text())["trials"]
frequencies = np.array([trial["frequency_hz"] for trial in trials])
tone = np.array([trial["error_tone_reduction_db"] for trial in trials])
rms = np.array([trial["error_ac_rms_reduction_db"] for trial in trials])
drift = np.array([trial["error_post_vs_pre_tone_db"] for trial in trials])
caution = np.abs(drift) > 1.0

with (out / "summary.csv").open("w", newline="") as file:
    writer = csv.writer(file)
    writer.writerow(["frequency_hz", "error_tone_reduction_db", "error_ac_rms_reduction_db",
                     "error_post_vs_pre_tone_db", "error_off_tone_fs", "error_on_tone_fs",
                     "error_peak_fs", "off_window_channel_correlation"])
    for trial in trials:
        error = trial["channels"]["right"]
        writer.writerow([trial["frequency_hz"], trial["error_tone_reduction_db"],
                         trial["error_ac_rms_reduction_db"], trial["error_post_vs_pre_tone_db"],
                         error["off_before"]["tone_amplitude_fs"], error["on_late"]["tone_amplitude_fs"],
                         error["peak_fs"], trial["off_window_channel_correlation"]])

fig, axes = plt.subplots(2, 1, figsize=(10, 7), sharex=True, constrained_layout=True)
x = np.arange(len(frequencies))
colors = ["#bd7d41" if flag else "#2878a8" for flag in caution]
axes[0].bar(x, tone, color=colors)
axes[0].set_ylabel("Error-mic tone reduction (dB)")
axes[0].set_ylim(0, max(tone) * 1.18)
axes[0].grid(axis="y", alpha=0.25)
for i, value in enumerate(tone):
    axes[0].text(i, value + 0.7, f"{value:.1f}", ha="center", va="bottom", fontsize=9)
axes[0].set_title("KR260 single-tone ANC sweep · 12 s ANC per frequency")
axes[0].legend(handles=[Patch(facecolor="#bd7d41", label="ANC-off baseline drift >1 dB")],
               loc="upper left")

axes[1].bar(x, rms, color="#4e9b67", alpha=0.85)
axes[1].set_ylabel("Error-mic AC RMS reduction (dB)")
axes[1].set_xlabel("Host speaker tone (Hz)")
axes[1].grid(axis="y", alpha=0.25)
axes[1].set_xticks(x, [str(frequency) for frequency in frequencies])
for i, value in enumerate(rms):
    axes[1].text(i, value + 0.3, f"{value:.1f}", ha="center", va="bottom", fontsize=9)
axes[1].set_ylim(0, max(rms) * 1.22)
fig.savefig(out / "tone_sweep.png", dpi=160)
plt.close(fig)
