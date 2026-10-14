"""Summarize raw ADC levels and saved SHAT for this identification run."""

import json
import wave
from pathlib import Path

import numpy as np


out = Path(__file__).resolve().parent


def read_pcm24(path):
    with wave.open(str(path), "rb") as wav:
        assert (wav.getnchannels(), wav.getsampwidth(), wav.getframerate()) == (1, 3, 24000)
        raw = np.frombuffer(wav.readframes(wav.getnframes()), dtype=np.uint8).reshape(-1, 3)
    unsigned = raw[:, 0].astype(np.int32) | (raw[:, 1].astype(np.int32) << 8) | (raw[:, 2].astype(np.int32) << 16)
    return (unsigned ^ 0x800000) - 0x800000


def stats(samples):
    values = samples.astype(np.int64)
    return {
        "frames": int(len(samples)),
        "peak_fraction": float(np.max(np.abs(values)) / 8388608),
        "rms_fraction": float(np.sqrt(np.mean(values.astype(np.float64) ** 2)) / 8388608),
        "clipped_samples": int(np.count_nonzero((values == 8388607) | (values == -8388608))),
    }


result = {"channels": {}, "shat": {}}
for side in ("left", "right"):
    background = read_pcm24(out / f"background_{side}.wav")
    recorded = read_pcm24(out / f"id_1_{side}.wav")
    assert len(background) == 72000 and len(recorded) == 624000
    result["channels"][side] = {
        "background": stats(background),
        "capture": stats(recorded),
        "before": stats(recorded[:72000]),
        "identification": stats(recorded[72000:552000]),
        "after": stats(recorded[552000:]),
    }

hex_lines = (out / "id_1_shat.hex").read_text().splitlines()
coefficients = [int(line, 16) for line in hex_lines]
result["shat"] = {"taps": len(coefficients), "nonzero_taps": sum(bool(value) for value in coefficients)}
result["transport_ok"] = (
    "ID_RECORD_PASS" in (out / "id_1.log").read_text()
    and "live_faults=0x0" in (out / "id_1.log").read_text()
    and "record_overflow=0" in (out / "id_1.log").read_text()
    and "capture_drop_count=0" in (out / "after.log").read_text()
)
result["unclipped"] = all(result["channels"][side]["capture"]["clipped_samples"] == 0 for side in ("left", "right"))
(out / "quality.json").write_text(json.dumps(result, indent=2) + "\n")
print(json.dumps(result, indent=2))
