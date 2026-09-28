#!/bin/bash
# Detect which /dev/uioN nodes are the kr260_axil_dma register bank and
# axi_dma -- these numbers are NOT fixed (shift depending on load order/
# other apps), see RUNBOOK.md section 7.
#
# Usage:
#   eval "$(scripts/find_uio.sh)"   # sets REG_UIO and DMA_UIO
#   scripts/find_uio.sh             # just prints them
set -e
REG_UIO=""
DMA_UIO=""
for f in /sys/class/uio/uio*/name; do
  [ -r "$f" ] || continue
  n=$(cat "$f")
  dev="/dev/$(basename "$(dirname "$f")")"
  case "$n" in
    kr260_axil_regs) REG_UIO="$dev" ;;
    dma)             DMA_UIO="$dev" ;;
  esac
done

if [ -z "$REG_UIO" ] || [ -z "$DMA_UIO" ]; then
  echo "# ERROR: could not find kr260_axil_regs/dma UIO devices." >&2
  echo "# Is kr260_axil_dma loaded? Try: scripts/load_app.sh" >&2
  exit 1
fi

echo "REG_UIO=$REG_UIO"
echo "DMA_UIO=$DMA_UIO"
