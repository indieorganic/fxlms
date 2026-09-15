#!/bin/bash
# One-shot ANC flow for trying the system with a real live signal:
# preflight check -> identify -> live, pausing to confirm between each
# step (since identify/live drive the real speaker and are worth a sanity
# check in between). Pass --yes/-y to run through without prompting.
#
# Usage: scripts/anc_run.sh [identify-seconds] [live-seconds] [--yes]
set -e
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

YES=0
ARGS=()
for a in "$@"; do
  if [ "$a" = "--yes" ] || [ "$a" = "-y" ]; then YES=1; else ARGS+=("$a"); fi
done
ID_T="${ARGS[0]:-30}"
LIVE_T="${ARGS[1]:-15}"

confirm() {
  [ "$YES" = "1" ] && return 0
  read -r -p "$1 [Y/n] " ans
  [ "$ans" = "n" ] || [ "$ans" = "N" ] && return 1
  return 0
}

echo "### Preflight"
"$DIR/scripts/anc_preflight.sh"
echo
confirm "Continue to identify (${ID_T}s)?" || { echo "Stopped after preflight."; exit 0; }

echo
echo "### Identify (${ID_T}s)"
"$DIR/scripts/anc_identify.sh" "$ID_T"

echo
confirm "Continue to live ANC (${LIVE_T}s)?" || { echo "Stopped after identify -- shat saved, run scripts/anc_live.sh whenever you're ready."; exit 0; }

echo
echo "### Live ANC (${LIVE_T}s)"
"$DIR/scripts/anc_live.sh" "$LIVE_T"
