#!/bin/bash
# Fast, safe, read-mostly health check -- run this first, before anything
# else, per RUNBOOK.md section 4's discipline (a bad AXI4-Lite transaction
# can wedge the whole bus fabric on this hardware).
set -e
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
eval "$("$DIR/scripts/find_uio.sh")"

echo "== status =="
sudo "$DIR/kr260_anc_tool" status -r "$REG_UIO" -u "$DMA_UIO"
echo
echo "== selftest =="
sudo "$DIR/kr260_anc_tool" selftest -r "$REG_UIO" -u "$DMA_UIO"
