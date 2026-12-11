#!/bin/bash
# 编译并打包 访达增强.app（主程序 + 访达扩展）和命令行测试工具 fp-cli。
#   ./build.sh            只编译，产物在 build/
#   ./build.sh dist       编译、签名、提交苹果公证，产出可以发给别人的 dist/$NAME.zip
#                         （先运行一次 xcrun notarytool store-credentials notary 存好凭据）
#   ./build.sh install    编译后装到 /Applications 并向系统登记扩展
set -euo pipefail
cd "$(dirname "$0")"

NAME="FinderPlus"
APP="build/$NAME.app"
EXT="$APP/Contents/PlugIns/${NAME}Ext.appex"
TARGET="$(uname -m)-apple-macos26.0"
SWIFT=(xcrun swiftc -O -swift-version 5 -target "$TARGET" -suppress-warnings)

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$EXT/Contents/MacOS" "$EXT/Contents/Resources"

echo "→ 主程序"
"${SWIFT[@]}" -module-name "$NAME" -parse-as-library \
  Sources/Shared/*.swift Sources/App/*.swift -o "$APP/Contents/MacOS/$NAME"

echo "→ 访达扩展"
"${SWIFT[@]}" -module-name "${NAME}Ext" -parse-as-library -application-extension \
  -Xlinker -e -Xlinker _NSExtensionMain \
  Sources/Shared/*.swift Sources/Ext/*.swift -o "$EXT/Contents/MacOS/${NAME}Ext"

echo "→ 命令行工具"
"${SWIFT[@]}" -module-name fpcli Sources/Shared/*.swift Sources/CLI/main.swift -o build/fp-cli

cp Resources/App-Info.plist "$APP/Contents/Info.plist"
cp Resources/Ext-Info.plist "$EXT/Contents/Info.plist"
if [ ! -f Resources/AppIcon.icns ]; then ./Scripts/make-icon.sh; fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp Resources/AppIcon.icns "$EXT/Contents/Resources/"

# 钥匙串里有 "Developer ID Application" 证书就用它（可以公证后发给别人）；没有就用本机临时签名。
SIGN_ID="${SIGN_ID:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)}"
if [ -n "$SIGN_ID" ] && [ "$SIGN_ID" != "-" ]; then TS="--timestamp"; else SIGN_ID="-"; TS=""; fi
echo "→ 签名（${SIGN_ID}）"
codesign --force --sign "$SIGN_ID" --options runtime $TS --entitlements Resources/Ext.entitlements "$EXT"
codesign --force --sign "$SIGN_ID" --options runtime $TS "$APP"
codesign --verify --deep --strict "$APP"
echo "✓ $APP"

if [ "${1:-}" = "install" ]; then
  DEST="/Applications/$NAME.app"
  pkill -x "$NAME" 2>/dev/null || true
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST"
  pluginkit -a "$DEST/Contents/PlugIns/${NAME}Ext.appex"
  # 让访达重新加载扩展
  pkill -f "$DEST/Contents/PlugIns/${NAME}Ext.appex" 2>/dev/null || true
  echo "✓ 已安装到 $DEST"
fi

if [ "${1:-}" = "dist" ]; then
  if [ "$SIGN_ID" = "-" ]; then echo "✗ 公证需要 Developer ID Application 证书"; exit 1; fi
  echo "→ 提交苹果公证（通常几分钟）"
  ditto -c -k --keepParent "$APP" "build/$NAME-notarize.zip"
  xcrun notarytool submit "build/$NAME-notarize.zip" --keychain-profile "${NOTARY_PROFILE:-notary}" --wait
  xcrun stapler staple "$APP"
  spctl --assess --type execute -vv "$APP"
  mkdir -p dist
  rm -f "dist/$NAME.zip"
  ditto -c -k --keepParent "$APP" "dist/$NAME.zip"
  echo "✓ dist/$NAME.zip 可以发给别人了"
fi
