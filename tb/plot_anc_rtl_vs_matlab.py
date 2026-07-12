#!/usr/bin/env python3
import argparse
from pathlib import Path
import pandas as pd
import matplotlib.pyplot as plt

Q = 23
SCALE = 1 << Q

def read_int_series(path: Path) -> pd.Series:
    vals = []
    with open(path, "r") as f:
        for line in f:
            s = line.strip()
            if not s:
                continue
            vals.append(int(s))
    return pd.Series(vals, dtype="int64")

def q23_to_float(s: pd.Series) -> pd.Series:
    return s.astype("float64") / SCALE

def main():
    ap = argparse.ArgumentParser(description="Plot RTL vs MATLAB ANC results")
    ap.add_argument("--rtl-dir", required=True, help="directory containing RTL dumps")
    ap.add_argument("--mat-dir", required=True, help="directory containing MATLAB reference vectors")
    ap.add_argument("--out", default=None, help="output png path")
    ap.add_argument("--prefix", default="anc_compare", help="prefix for output files when --out is not given")
    ap.add_argument("--fs", type=float, default=24000.0, help="sampling rate for time axis")
    ap.add_argument("--max-samples", type=int, default=None, help="optional truncation for plotting")
    args = ap.parse_args()

    rtl_dir = Path(args.rtl_dir)
    mat_dir = Path(args.mat_dir)

    y_rtl = read_int_series(rtl_dir / "y_rtl_q23.txt")
    e_rtl = read_int_series(rtl_dir / "err_rtl_q23.txt")
    y_mat = read_int_series(mat_dir / "y_q23_int.txt")
    e_mat = read_int_series(mat_dir / "e_q23_int.txt")

    n_y = min(len(y_rtl), len(y_mat))
    n_e = min(len(e_rtl), len(e_mat))

    if args.max_samples is not None:
        n_y = min(n_y, args.max_samples)
        n_e = min(n_e, args.max_samples)

    y_rtl = y_rtl.iloc[:n_y].reset_index(drop=True)
    y_mat = y_mat.iloc[:n_y].reset_index(drop=True)
    e_rtl = e_rtl.iloc[:n_e].reset_index(drop=True)
    e_mat = e_mat.iloc[:n_e].reset_index(drop=True)

    dy = y_rtl - y_mat
    de = e_rtl - e_mat

    stats = pd.DataFrame({
        "signal": ["y", "e"],
        "samples": [n_y, n_e],
        "mismatch_count": [int((dy != 0).sum()), int((de != 0).sum())],
        "mean_abs_err_lsb": [float(dy.abs().mean()), float(de.abs().mean())],
        "max_abs_err_lsb": [int(dy.abs().max()), int(de.abs().max())],
    })
    stats_path = rtl_dir / f"{args.prefix}_stats.csv"
    stats.to_csv(stats_path, index=False)

    t_y = pd.Series(range(n_y), dtype="float64") / args.fs
    t_e = pd.Series(range(n_e), dtype="float64") / args.fs

    fig = plt.figure(figsize=(12, 10))

    ax1 = fig.add_subplot(3, 1, 1)
    ax1.plot(t_y, q23_to_float(y_mat), label="MATLAB y")
    ax1.plot(t_y, q23_to_float(y_rtl), label="RTL y", alpha=0.8)
    ax1.set_title("ANC output y[n]")
    ax1.set_xlabel("Time (s)")
    ax1.set_ylabel("Q1.23")
    ax1.grid(True)
    ax1.legend()

    ax2 = fig.add_subplot(3, 1, 2)
    ax2.plot(t_e, q23_to_float(e_mat), label="MATLAB e")
    ax2.plot(t_e, q23_to_float(e_rtl), label="RTL e", alpha=0.8)
    ax2.set_title("Residual e[n]")
    ax2.set_xlabel("Time (s)")
    ax2.set_ylabel("Q1.23")
    ax2.grid(True)
    ax2.legend()

    ax3 = fig.add_subplot(3, 1, 3)
    ax3.plot(t_y, dy.astype("float64"), label="y RTL-MATLAB")
    if n_e == n_y:
        ax3.plot(t_e, de.astype("float64"), label="e RTL-MATLAB", alpha=0.8)
    ax3.set_title("Difference in LSB")
    ax3.set_xlabel("Time (s)")
    ax3.set_ylabel("LSB")
    ax3.grid(True)
    ax3.legend()

    fig.tight_layout()
    out_path = Path(args.out) if args.out else rtl_dir / f"{args.prefix}.png"
    fig.savefig(out_path, dpi=150)
    plt.close(fig)

    print("Wrote:", out_path)
    print("Wrote:", stats_path)
    print(stats.to_string(index=False))

if __name__ == "__main__":
    main()
