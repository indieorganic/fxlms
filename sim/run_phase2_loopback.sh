#!/usr/bin/env bash
set -euo pipefail

source /home/harry/xc2403.env

script_dir="$(cd "$(dirname "$0")" && pwd)"
repo_dir="$(cd "${script_dir}/.." && pwd)"

xrun -64bit -clean -sv -timescale 1ns/1ps \
  "${repo_dir}/rtl/audio_axis_loopback.sv" \
  "${repo_dir}/tb/tb_audio_axis_loopback.sv"
