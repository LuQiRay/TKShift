#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/Build/Products/Release-iphoneos/TKShift.app"
OUT="$ROOT/out"
if [ ! -d "$APP" ]; then
  echo "TKShift.app not found at $APP" >&2
  exit 1
fi
rm -rf "$OUT/Payload"
mkdir -p "$OUT/Payload"
cp -R "$APP" "$OUT/Payload/"
rm -f "$OUT/TKShift-unsigned.ipa"
(cd "$OUT" && zip -qry TKShift-unsigned.ipa Payload)
ls -lh "$OUT/TKShift-unsigned.ipa"
