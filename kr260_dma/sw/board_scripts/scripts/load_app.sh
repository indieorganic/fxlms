#!/bin/bash
# Install and load the kr260_axil_dma bitstream, and make sure u-dma-buf
# is loaded (needed for WAV play/record; not persisted across reboots,
# see RUNBOOK.md section 3 / 7).
set -e
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if ! lsmod | grep -q u_dma_buf; then
  echo "loading u-dma-buf (4 MiB)..."
  sudo insmod ~/udmabuf/u-dma-buf.ko udmabuf0=4194304
else
  echo "u-dma-buf already loaded."
fi

echo "installing app bundle..."
sudo mkdir -p /lib/firmware/xilinx/kr260_axil_dma
sudo cp "$DIR/app/kr260_axil_dma_top.bit.bin" \
        "$DIR/app/kr260_axil_dma_top.dtbo" \
        "$DIR/app/shell.json" \
        /lib/firmware/xilinx/kr260_axil_dma/

echo "reloading app..."
sudo xmutil unloadapp || true
sudo xmutil loadapp kr260_axil_dma

sleep 1
echo
echo "UIO devices now present:"
for f in /sys/class/uio/uio*/name; do
  printf '  %s: %s\n' "$(basename "$(dirname "$f")")" "$(cat "$f")"
done
echo
"$DIR/scripts/find_uio.sh"
