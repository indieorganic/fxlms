#!/bin/bash
# Watch ADC/DAC peak levels and fault flags live, without changing mode.
# Handy for the physical channel-mapping tap test (LAB_GUIDE.md section 2)
# or just eyeballing levels before running identify/live.
#
# Usage: scripts/anc_monitor.sh [seconds]
set -e
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
eval "$("$DIR/scripts/find_uio.sh")"
T="${1:-10}"
sudo "$DIR/kr260_anc_tool" monitor -t "$T" -r "$REG_UIO" -u "$DMA_UIO"
