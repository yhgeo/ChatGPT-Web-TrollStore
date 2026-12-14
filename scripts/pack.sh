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

# 生成三档图标（纯色 + SF Symbol 不方便在 CI 做，用 Python 画一个圆角方块）
python3 - "$APP" <<'PY'
import sys, struct, zlib, os
app = sys.argv[1]

def png(path, size, rgb):
    # 极简 PNG：纯色方块，带 alpha
    w = h = size
    raw = b''
    row = bytes(rgb) * w
    for y in range(h):
        raw += b'\x00' + row
    def chunk(tag, data):
        c = struct.pack('>I', len(data)) + tag + data
        return c + struct.pack('>I', zlib.crc32(tag + data) & 0xffffffff)
    ihdr = struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)
    data = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', ihdr) + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b'')
    open(path, 'wb').write(data)

for size, name in [(60, 'AppIcon60x60@2x.png'), (60, 'AppIcon60x60@3x.png'),
                   (76, 'AppIcon76x76@2x~ipad.png'), (1024, 'AppIcon1024.png')]:
    png(os.path.join(app, name), size * (3 if '@3x' in name else 2 if '@2x' in name else 1), (16, 163, 127))
PY

# 让系统认图标
python3 - "$APP" <<'PY'
import sys, plistlib, os
app = sys.argv[1]
p = os.path.join(app, 'Info.plist')
d = plistlib.load(open(p, 'rb'))
d['CFBundleIconFiles'] = ['AppIcon60x60']
d['CFBundleIcons'] = {'CFBundlePrimaryIcon': {'CFBundleIconFiles': ['AppIcon60x60'],
                                              'CFBundleIconName': 'AppIcon'}}
plistlib.dump(d, open(p, 'wb'), fmt=plistlib.FMT_BINARY)
PY

zip -qry "$OUT" Payload
echo "tipa -> $OUT  $(du -h "$OUT" | cut -f1)"
