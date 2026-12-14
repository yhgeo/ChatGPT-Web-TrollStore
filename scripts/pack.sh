#!/bin/bash
# pack.sh <binary> —— 组装 Payload 并压成 tipa
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="${1:-ChatGPTWeb}"
case "$BIN" in /*) ;; *) BIN="$ROOT/$BIN" ;; esac
OUT="$ROOT/ChatGPTWeb.tipa"
APP="Payload/ChatGPTWeb.app"

rm -rf "$ROOT/build"
mkdir -p "$ROOT/build/$APP"
cd "$ROOT/build"

cp "$BIN" "$APP/ChatGPTWeb"
cp "$ROOT/Resources/Info.plist" "$APP/Info.plist"
chmod 755 "$APP/ChatGPTWeb"

# 官方图标：Resources/AppIcon-1024.png（App Store 原图），用 sips 出各档
ICON="$ROOT/Resources/AppIcon-1024.png"
if [ -f "$ICON" ]; then
  cp "$ICON" "$APP/AppIcon1024.png"
  if command -v sips >/dev/null 2>&1; then
    sips -z 120 120 "$ICON" --out "$APP/AppIcon60x60@2x.png"    >/dev/null
    sips -z 180 180 "$ICON" --out "$APP/AppIcon60x60@3x.png"    >/dev/null
    sips -z 152 152 "$ICON" --out "$APP/AppIcon76x76@2x~ipad.png" >/dev/null
  else
    for f in "AppIcon60x60@2x.png" "AppIcon60x60@3x.png" "AppIcon76x76@2x~ipad.png"; do
      cp "$ICON" "$APP/$f"
    done
  fi
  echo "icon: official 1024 -> 120/180/152"
fi

# 让系统认图标
python3 - "$APP" <<'PY'
import sys, plistlib, os
app = sys.argv[1]
p = os.path.join(app, 'Info.plist')
d = plistlib.load(open(p, 'rb'))
# 只走 CFBundleIconFiles。CFBundleIconName 指向 Assets.car 里的名字，
# 我们没有 asset catalog，写上去反而会让 iOS 找不到图标。
d['CFBundleIconFiles'] = ['AppIcon60x60', 'AppIcon76x76']
d.pop('CFBundleIcons', None)
plistlib.dump(d, open(p, 'wb'), fmt=plistlib.FMT_BINARY)
PY

zip -qry "$OUT" Payload
echo "tipa -> $OUT  $(du -h "$OUT" | cut -f1)"
