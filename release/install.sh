#!/usr/bin/env bash
# Flash a built nano 7G firmware MSE over DFU. LINUX ONLY (macOS cannot flash the recovery
# stage; see docs/HOW_IT_WORKS.md section 8). Tested on Fedora, x86-64.
#
#   sudo release/install.sh --backup ./ipod-backup.img        # 1. back up the whole device first
#   sudo release/install.sh --mse ./Firmware-nano7-btfix.MSE  # 2. flash
#
# Put the nano in DFU first (for each run): hold Home + Sleep/Wake ~10s until the screen is black
# and STAYS black; `lsusb` should list 05ac:1234. Use a USB-A to Lightning cable (USB-C to
# Lightning did not work).
#
# --backup reads the complete device storage into a new image file and writes nothing to the
# device. The image is the size of the iPod's storage (about 16 GB), so make sure there is room.
#
# To revert: build a stock MSE (release/build.sh --stock) and flash that the same way.
set -euo pipefail
WIND3X_URL="https://github.com/freemyipod/wInd3x.git"
WIND3X_COMMIT="7c7c4d83c8b923f29e7559585b2cdbbf4e028045"
REPO="$(cd "$(dirname "$0")/.." && pwd)"

MSE=""; BACKUP=""
while [[ $# -gt 0 ]]; do case "$1" in
  --mse) MSE=$2; shift 2;;
  --backup) BACKUP=$2; shift 2;;
  *) echo "unknown arg: $1" >&2; exit 2;;
esac; done
usage(){ echo "usage: sudo $0 --mse <Firmware.MSE> | --backup <image file>" >&2; exit 2; }
[[ -n $MSE || -n $BACKUP ]] || usage
[[ -z $MSE || -z $BACKUP ]] || { echo "--mse and --backup are separate runs; back up first." >&2; exit 2; }
[[ -z $MSE || -f $MSE ]] || { echo "no such MSE: $MSE" >&2; exit 1; }
[[ -z $BACKUP || ! -e $BACKUP ]] || { echo "refusing to overwrite existing backup: $BACKUP" >&2; exit 1; }
[[ $(uname -s) == Linux ]] || { echo "flashing must run on Linux (not $(uname -s))." >&2; exit 1; }

# ---- wInd3x: use a provided binary, or build from source (needs go) ----
# Stock wInd3x has no `restore --firmware` / `--backup`; src/wind3x_nano7.patch (from
# nano7-untethered) adds them. A provided WIND3X binary must include that patch.
W="${WIND3X:-}"
if [[ -z $W ]]; then
  BUILD="$REPO/.build"; mkdir -p "$BUILD"
  W="$BUILD/wInd3x-nano7"
  if [[ ! -x $W ]]; then
    command -v go >/dev/null || { echo "need 'go' to build wInd3x, or set WIND3X=/path/to/wInd3x" >&2; exit 1; }
    command -v git >/dev/null || { echo "need git" >&2; exit 1; }
    echo ">> building wInd3x @ ${WIND3X_COMMIT:0:12} + wind3x_nano7.patch"
    rm -rf "$BUILD/wInd3x-src"
    git clone -q "$WIND3X_URL" "$BUILD/wInd3x-src"
    git -C "$BUILD/wInd3x-src" checkout -q "$WIND3X_COMMIT"
    git -C "$BUILD/wInd3x-src" apply "$REPO/src/wind3x_nano7.patch"
    ( cd "$BUILD/wInd3x-src" && go build -o "$W" ./cmd/wInd3x )
  fi
fi
"$W" restore --help 2>&1 | grep -q -- "--firmware" || {
  echo "$W lacks 'restore --firmware'; it is not built with src/wind3x_nano7.patch." >&2; exit 1; }

command -v lsusb >/dev/null && { lsusb | grep -q "05ac:1234" || {
  echo "nano not in DFU (need 05ac:1234 in lsusb). Enter DFU and retry." >&2; exit 1; }; }

# wInd3x exits 0 even when a command fails, so look for its "Error:" line instead.
wind3x(){
  local log; log=$(mktemp)
  "$W" "$@" 2>&1 | tee "$log"
  if grep -q "^Error:" "$log"; then rm -f "$log"; echo ">> wInd3x failed (see above)." >&2; exit 1; fi
  rm -f "$log"
}

if [[ -n $BACKUP ]]; then
  echo ">> backing up the whole device to $BACKUP  (read-only, nothing is written to the nano)"
  wind3x restore --backup "$BACKUP"
  [[ -s $BACKUP ]] || { echo ">> backup failed: $BACKUP was not written." >&2; exit 1; }
  echo ">> backup done. Keep $BACKUP safe; put the nano back in DFU to flash."
  exit 0
fi

echo ">> flashing $MSE  (non-full restore: your music/data partition is preserved)"
wind3x restore --firmware "$MSE"
echo ">> done. The nano should restart. Connect your AirPods and play."
