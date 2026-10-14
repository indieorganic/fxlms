#!/usr/bin/env python3
"""Plot a KR260 live-record capture and quantify its tonal ANC result."""

import argparse
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from scipy.io import wavfile
from scipy.signal import welch


def arguments():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--directory", type=Path, default=Path("."),
                        help="repeat script output directory (default: current directory)")
    parser.add_argument("--reference", type=Path, help="reference/left WAV override")
    parser.add_argument("--error", type=Path, help="error/right WAV override")
    parser.add_argument("--markers", type=Path, help="marker text file override")
    parser.add_argument("--output", type=Path, help="PNG output (default: DIRECTORY/anc_result.png)")
    parser.add_argument("--tone", type=float, default=300.0, help="tone frequency in Hz")
    args = parser.parse_args()
    args.reference = args.reference or args.directory / "reference.wav"
    args.error = args.error or args.directory / "error.wav"
    args.markers = args.markers or args.directory / "markers.txt"
    args.output = args.output or args.directory / "anc_result.png"
    if args.tone <= 0:
        parser.error("--tone must be positive")
    return args


def load_wav(path):
    rate, data = wavfile.read(path)
    if data.ndim != 1 or not np.issubdtype(data.dtype, np.integer):
        raise ValueError(f"expected mono PCM WAV: {path}")
    full_scale = float(1 << (8 * data.dtype.itemsize - 1))
    return rate, data.astype(np.float64) / full_scale


def load_markers(path, rate, length):
    values = {}
    required = ("sample_rate", "frames", "anc_first_frame", "anc_last_frame")
    for line in path.read_text().splitlines():
        if "=" in line:
            key, value = line.split("=", 1)
            # Alternative cores add algorithm names and diagnostic counters.
            if key.strip() in required:
                values[key.strip()] = int(value.strip())
    if any(key not in values for key in required):
        raise ValueError(f"missing required marker fields in {path}")
    start, stop = values["anc_first_frame"], values["anc_last_frame"]
    if values["sample_rate"] != rate or values["frames"] != length or not 0 < start < stop < length:
        raise ValueError("marker timing or frame count does not match the WAV files")
    return start, stop


def tone_amplitude(samples, rate, frequency):
    # Least-squares sinusoid fit also works when a window is not an exact tone period.
    n = np.arange(len(samples))
    phase = 2 * np.pi * frequency * n / rate
    design = np.column_stack((np.cos(phase), np.sin(phase), np.ones(len(samples))))
    coeff, _, _, _ = np.linalg.lstsq(design, samples, rcond=None)
    return float(np.hypot(coeff[0], coeff[1]))


def window_data(samples, start, stop, rate):
    # A 1 s settled baseline, a 4 s late-on window, and a 1 s post baseline.
    before = samples[max(0, start - 2 * rate):max(0, start - rate)]
    on = samples[max(start, stop - 4 * rate):stop]
    after = samples[min(len(samples), stop + rate):min(len(samples), stop + 2 * rate)]
    if min(map(len, (before, on, after))) < rate // 2:
        raise ValueError("capture is too short for settled before/on/after analysis")
    return before, on, after


def rms_trace(samples, rate, block_seconds=0.1):
    block = max(1, round(rate * block_seconds))
    count = len(samples) // block
    values = samples[:count * block].reshape(count, block)
    return (np.arange(count) + 0.5) * block / rate, np.sqrt(np.mean(values * values, axis=1))


def tone_trace(samples, rate, frequency, block_seconds=0.5):
    block = max(1, round(rate * block_seconds))
    count = len(samples) // block
    amplitudes = [tone_amplitude(samples[i * block:(i + 1) * block], rate, frequency)
                  for i in range(count)]
    return (np.arange(count) + 0.5) * block / rate, np.asarray(amplitudes)


def dbfs(value):
    return 20 * np.log10(np.maximum(value, 1e-12))


def main():
    args = arguments()
    rate, reference = load_wav(args.reference)
    error_rate, error = load_wav(args.error)
    if rate != error_rate or len(reference) != len(error):
        raise ValueError("reference and error WAVs must have the same rate and length")
    if args.tone >= rate / 2:
        raise ValueError("tone frequency must be below the WAV Nyquist frequency")
    start, stop = load_markers(args.markers, rate, len(error))
    off, on, after = window_data(error, start, stop, rate)
    reference_off, reference_on, _ = window_data(reference, start, stop, rate)
    levels = [tone_amplitude(x, rate, args.tone) for x in (off, on, after)]
    ref_levels = [tone_amplitude(x, rate, args.tone) for x in (reference_off, reference_on)]
    reduction = 20 * np.log10(levels[0] / max(levels[1], 1e-12))

    fig, axes = plt.subplots(3, 1, figsize=(12, 10), constrained_layout=True)
    for ax in axes[:2]:
        ax.axvspan(start / rate, stop / rate, color="tab:green", alpha=0.10, label="ANC on")
        ax.axvline(start / rate, color="tab:green", lw=1)
        ax.axvline(stop / rate, color="tab:green", lw=1)

    time_ref, rms_ref = rms_trace(reference, rate)
    time_err, rms_err = rms_trace(error, rate)
    axes[0].plot(time_ref, dbfs(rms_ref), label="Reference", lw=1)
    axes[0].plot(time_err, dbfs(rms_err), label="Error", lw=1)
    axes[0].set(ylabel="RMS (dBFS)", title="Raw board ADC level, 100 ms windows")
    axes[0].legend(loc="best")

    time_ref, tone_ref = tone_trace(reference, rate, args.tone)
    time_err, tone_err = tone_trace(error, rate, args.tone)
    axes[1].plot(time_ref, dbfs(tone_ref), label="Reference", lw=1)
    axes[1].plot(time_err, dbfs(tone_err), label="Error", lw=1)
    axes[1].set(ylabel=f"{args.tone:g} Hz amplitude (dBFS)",
                title=f"Error tone reduction: {reduction:.2f} dB (settled before vs late ANC)")
    axes[1].legend(loc="best")

    for samples, label, color in ((off, "ANC off", "tab:red"), (on, "ANC on", "tab:blue")):
        frequencies, power = welch(samples, fs=rate, nperseg=min(rate, len(samples)),
                                   scaling="spectrum")
        axes[2].plot(frequencies, 10 * np.log10(np.maximum(power, 1e-24)),
                     label=label, color=color, lw=1)
    axes[2].set(xlim=(0, min(1500, rate / 2)), xlabel="Frequency (Hz)",
                ylabel="Power (dBFS/bin)", title="Error spectrum: settled ANC off vs late ANC on")
    axes[2].legend(loc="best")
    for ax in axes:
        ax.grid(True, alpha=0.3)
    fig.suptitle(f"KR260 electrical ANC capture: {args.error.name}")
    args.output.parent.mkdir(parents=True, exist_ok=True)
    fig.savefig(args.output, dpi=150)
    plt.close(fig)
    print(f"Saved {args.output}")
    print(f"ANC on: {start/rate:.3f}..{stop/rate:.3f} s")
    print(f"{args.tone:g} Hz error amplitude before/on/after: "
          f"{levels[0]:.9g} / {levels[1]:.9g} / {levels[2]:.9g}")
    print(f"{args.tone:g} Hz reference amplitude before/on: "
          f"{ref_levels[0]:.9g} / {ref_levels[1]:.9g}")
    print(f"Tone reduction: {reduction:.3f} dB")


if __name__ == "__main__":
    main()
