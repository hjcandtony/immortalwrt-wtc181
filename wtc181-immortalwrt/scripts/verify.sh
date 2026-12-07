#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IMG=$(find "$ROOT/openwrt/bin/targets/ramips/mt7621" -type f \
      \( -name '*tplink_wtc181*initramfs-kernel.bin' \
         -o -name '*tplink_wtc181*initramfs*.bin' \) -print -quit)

[ -n "$IMG" ] || { echo "ERROR: no initramfs image"; exit 1; }
MAGIC=$(xxd -p -l 4 "$IMG")
[ "$MAGIC" = "27051956" ] || { echo "ERROR: magic=$MAGIC"; exit 1; }

echo "image: $IMG"
echo "size:  $(stat -c %s "$IMG") bytes"
echo "md5:   $(md5sum "$IMG" | cut -d' ' -f1)"
echo "uImage header OK"
