#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/App/Hotd0g"
LIC="$ROOT/third_party/hotd0g"
BASE="https://raw.githubusercontent.com/lostfnm/hotd0g/main"
mkdir -p "$DEST" "$LIC"
curl -fsSL "$BASE/poc/hotd0g/Hotd0gShim.h" -o "$DEST/Hotd0gShim.h"
curl -fsSL "$BASE/poc/hotd0g/Hotd0gShim.m" -o "$DEST/Hotd0gShim.m"
curl -fsSL "$BASE/LICENSE" -o "$LIC/LICENSE"
echo "Hotd0g shim vendored into $DEST"
wc -l "$DEST/Hotd0gShim.h" "$DEST/Hotd0gShim.m"
