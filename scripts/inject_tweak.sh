#!/usr/bin/env bash
# 用法: scripts/inject_tweak.sh <解密后的TikTok.ipa> <TKShiftHook.dylib> [输出.ipa]
# 需要: insert_dylib (https://github.com/tyilo/insert_dylib)
# 产物是「已注入但未重签」的 ipa；之后按 README 的“轨道 B”步骤用 ldid / codesign 重签。
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IPA="${1:?usage: inject_tweak.sh <decrypted.ipa> <TKShiftHook.dylib> [out.ipa]}"
DYLIB="${2:?usage: inject_tweak.sh <decrypted.ipa> <TKShiftHook.dylib> [out.ipa]}"
OUT="${3:-$ROOT/out/TikTok_TKShift.ipa}"

command -v insert_dylib >/dev/null || { echo "缺少 insert_dylib"; exit 1; }
[ -f "$IPA" ] || { echo "ipa 不存在: $IPA"; exit 1; }
[ -f "$DYLIB" ] || { echo "dylib 不存在: $DYLIB"; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
unzip -q "$IPA" -d "$WORK"
APP="$WORK/Payload/TikTok.app"
[ -d "$APP" ] || { echo "Payload/TikTok.app 不存在"; exit 1; }

mkdir -p "$APP/Frameworks"
cp "$DYLIB" "$APP/Frameworks/TKShiftHook.dylib"
insert_dylib --strip-codesig --inplace "@executable_path/Frameworks/TKShiftHook.dylib" "$APP/TikTok"

mkdir -p "$(dirname "$OUT")"
rm -f "$OUT"
(cd "$WORK" && zip -qry "$OUT" Payload)
echo "已注入（未重签）: $OUT"
echo "下一步重签："
echo "  ldid -S \"$APP/TikTok\" && ldid -S \"$APP/Frameworks/TKShiftHook.dylib\""
echo "  (cd \"$WORK\" && zip -qry \"$OUT\" Payload)   # TrollStore 直接安装"
