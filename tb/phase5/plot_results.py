#!/usr/bin/env python3
"""Render simulation CSV results without a MATLAB graphics backend."""
import argparse
import os
import tempfile
from pathlib import Path

os.environ.setdefault("MPLCONFIGDIR", str(Path(tempfile.gettempdir()) / "fxlms-matplotlib"))

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np


def render(directory, prefix="serial", sign=1):
    data = np.loadtxt(directory / f"{prefix}_anc.csv", delimiter=",", skiprows=1)
    coeff = np.loadtxt(directory / f"{prefix}_shat.csv", delimiter=",")[:, 1] / 2**23
    truth = np.zeros(len(coeff))
    truth[[6, 14, 32]] = sign * np.array([0.5, -0.25, 0.125])
    block = 240
    count = len(data) // block
    chunks = data[:count * block].reshape(count, block, 5)
    reduction = 10 * np.log10(np.maximum(1, (chunks[:, :, 2] ** 2).sum(axis=1)) /
                             np.maximum(1, (chunks[:, :, 3] ** 2).sum(axis=1)))
    fig, axes = plt.subplots(3, 1, figsize=(10, 8), constrained_layout=True)
    axes[0].plot(np.arange(1, count + 1) * block / 24000, reduction, color="#2069a8")
    axes[0].set(xlabel="ANC time (s)", ylabel="Reduction (dB)",
                title=f"{directory.name}: {'path-reversal recovery' if sign < 0 else 'ANC convergence'}")
    axes[1].plot(truth[:64], "o-", ms=3, label="True effective path", color="#2069a8")
    axes[1].plot(coeff[:64], "x", ms=4, label="Estimated path", color="#bd5e13")
    axes[1].set(xlabel="Tap (first 64)", ylabel="Q1.23 real value")
    axes[1].legend()
    axes[2].plot((coeff - truth) * 2**23, lw=0.8, color="#7c4793")
    axes[2].set(xlabel="Tap (all 750)", ylabel="Coefficient error (LSB)")
    for axis in axes:
        axis.grid(alpha=0.25)
    fig.savefig(directory / ("convergence.png" if sign > 0 else "reid_convergence.png"), dpi=160)
    plt.close(fig)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("results", type=Path)
    args = parser.parse_args()
    for scenario in ("white", "tone", "known"):
        directory = args.results / f"serial_{scenario}"
        if (directory / "serial_anc.csv").is_file():
            render(directory)
        if (directory / "reid_anc.csv").is_file():
            render(directory, "reid", -1)


if __name__ == "__main__":
    main()
