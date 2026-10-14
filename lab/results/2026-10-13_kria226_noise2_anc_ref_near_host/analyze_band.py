"""Measure the injected 180-1000 Hz band in equal ANC-off/on windows."""
import json
import wave
from pathlib import Path

import numpy as np
from scipy.signal import periodogram

OUT = Path(__file__).resolve().parent
META = json.loads((OUT / "capture.json").read_text())
FS = 24000
FIRST = META["markers"]["anc_first_frame"]
LAST = META["markers"]["anc_last_frame"]
BOUNDS = {
    "off_before": (int(FIRST - 2.5 * FS), int(FIRST - 0.5 * FS)),
    "on_late": (int(LAST - 2.5 * FS), int(LAST - 0.5 * FS)),
    "off_after": (int(LAST + 0.5 * FS), int(LAST + 2.5 * FS)),
}


def read(path):
    with wave.open(str(path), "rb") as wav:
        assert wav.getnchannels() == 1 and wav.getsampwidth() == 3
        assert wav.getframerate() == FS
        a = np.frombuffer(wav.readframes(wav.getnframes()), np.uint8)
    a = a.reshape(-1, 3).astype(np.int32)
    v = a[:, 0] | (a[:, 1] << 8) | (a[:, 2] << 16)
    return ((v ^ 0x800000) - 0x800000).astype(np.float64) / 8388608


channels = {"reference": read(OUT / "ref_mic.wav"),
            "error": read(OUT / "err_mic.wav")}
report = {"windows": BOUNDS, "channels": {}}
for name, samples in channels.items():
    report["channels"][name] = {}
    for label, (start, end) in BOUNDS.items():
        segment = samples[start:end]
        freqs, psd = periodogram(segment - np.mean(segment), FS,
                                 window="hann", scaling="density")
        df = freqs[1] - freqs[0]
        injected = (freqs >= 180) & (freqs <= 1000)
        nontone = injected.copy()
        for tone in (300, 440, 600):
            nontone &= abs(freqs - tone) > 5
        report["channels"][name][label] = {
            "injected_180_1000_rms": float(np.sqrt(np.sum(psd[injected]) * df)),
            "injected_nontone_rms": float(np.sqrt(np.sum(psd[nontone]) * df)),
        }
for metric in ("injected_180_1000_rms", "injected_nontone_rms"):
    before = report["channels"]["error"]["off_before"][metric]
    during = report["channels"]["error"]["on_late"][metric]
    after = report["channels"]["error"]["off_after"][metric]
    report["error_" + metric + "_reduction_db"] = float(20 * np.log10(before / during))
    report["error_" + metric + "_off_after_vs_before_db"] = float(20 * np.log10(after / before))
(OUT / "band_analysis.json").write_text(json.dumps(report, indent=2) + "\n")
print(json.dumps({k: v for k, v in report.items() if k.startswith("error_")}, indent=2))
