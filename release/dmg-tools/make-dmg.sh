#!/bin/bash
# 把一个已公证的 app 做成"拖进应用程序"式的安装盘（.dmg）。
#   make-dmg.sh <App路径> <盘名> <安装说明.txt> <输出.dmg>
# 做完会用 Developer ID 给安装盘签名、提交公证并附上凭证（需要钥匙串里的 notary 凭据）。
# 设 NO_NOTARIZE=1 可以只做盘不公证。
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
APP="$1"; VOL="$2"; GUIDE="$3"; OUT="$4"
APPNAME="$(basename "$APP")"
WORK="$(mktemp -d)"
trap 'hdiutil detach "/Volumes/$VOL" -quiet 2>/dev/null || true; rm -rf "$WORK"' EXIT

# 背景图（普通屏 + 高清屏合成一张）
if [ ! -f "$HERE/bg.tiff" ]; then
  xcrun swiftc -O -suppress-warnings "$HERE/make-bg.swift" -o "$WORK/make-bg"
  "$WORK/make-bg" "$WORK/bg.png" 1
  "$WORK/make-bg" "$WORK/bg@2x.png" 2
  tiffutil -cathidpicheck "$WORK/bg.png" "$WORK/bg@2x.png" -out "$HERE/bg.tiff" >/dev/null
fi

mkdir -p "$WORK/src/.background"
ditto "$APP" "$WORK/src/$APPNAME"
ln -s /Applications "$WORK/src/Applications"
cp "$GUIDE" "$WORK/src/安装说明.txt"
cp "$HERE/bg.tiff" "$WORK/src/.background/bg.tiff"

hdiutil detach "/Volumes/$VOL" -quiet 2>/dev/null || true
hdiutil create -srcfolder "$WORK/src" -volname "$VOL" -fs HFS+ -format UDRW -ov "$WORK/rw.dmg" >/dev/null
hdiutil attach "$WORK/rw.dmg" -noautoopen -quiet

# 让访达摆好窗口：大小、背景、图标位置
LAYOUT=ok
osascript <<OSA || LAYOUT=failed
tell application "Finder"
  tell disk "$VOL"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 800, 608}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 104
    set text size of opts to 13
    set background picture of opts to file ".background:bg.tiff"
    set position of item "$APPNAME" of container window to {170, 170}
    set position of item "Applications" of container window to {430, 170}
    set position of item "安装说明.txt" of container window to {300, 360}
    update without registering applications
    delay 1
    close
  end tell
end tell
OSA
sync; sleep 1
hdiutil detach "/Volumes/$VOL" -quiet
rm -f "$OUT"
hdiutil convert "$WORK/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$OUT" >/dev/null
echo "布局：$LAYOUT"

SIGN_ID="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)"
if [ -n "$SIGN_ID" ]; then codesign --force --sign "$SIGN_ID" --timestamp "$OUT"; fi
if [ -z "${NO_NOTARIZE:-}" ] && [ -n "$SIGN_ID" ]; then
  xcrun notarytool submit "$OUT" --keychain-profile "${NOTARY_PROFILE:-notary}" --wait | grep -E "status|id:" | tail -2
  xcrun stapler staple "$OUT" | tail -1
fi
echo "✓ $OUT"
