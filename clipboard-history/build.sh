#!/bin/bash
# 编译并打包 剪贴板历史.app 和命令行自测工具 ch-cli。
#   ./build.sh            只编译，产物在 build/
#   ./build.sh test       编译后跑一遍自测
#   ./build.sh install    编译、自测，然后装到 /Applications 并启动
#   ./build.sh dist       编译、自测、提交苹果公证，产出可以发给别人的 dist/ClipboardHistory.zip
#
# 签名：钥匙串里有 "Developer ID Application" 证书就用它（重装后系统授权不丢，也能公证）；
# 没有就用本机临时签名。也可以用环境变量 SIGN_ID 指定。
# 公证：先运行一次  xcrun notarytool store-credentials notary  存好凭据（见 README）。
set -euo pipefail
cd "$(dirname "$0")"

NAME="ClipboardHistory"
APP="build/$NAME.app"
TARGET="$(uname -m)-apple-macos26.0"
SWIFT=(xcrun swiftc -O -swift-version 5 -target "$TARGET" -suppress-warnings)

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "→ 主程序"
"${SWIFT[@]}" -module-name "$NAME" -parse-as-library \
  Sources/Shared/*.swift Sources/App/*.swift -o "$APP/Contents/MacOS/$NAME"

echo "→ 命令行工具"
"${SWIFT[@]}" -module-name chcli Sources/Shared/*.swift Sources/CLI/main.swift -o build/ch-cli

cp Resources/App-Info.plist "$APP/Contents/Info.plist"
if [ ! -f Resources/AppIcon.icns ]; then ./Scripts/make-icon.sh; fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/"

SIGN_ID="${SIGN_ID:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)}"
if [ -n "$SIGN_ID" ] && [ "$SIGN_ID" != "-" ]; then
  echo "→ 签名（${SIGN_ID}）"
  codesign --force --sign "$SIGN_ID" --options runtime --timestamp "$APP"
else
  SIGN_ID="-"
  echo "→ 签名（本机临时签名）"
  codesign --force --sign - --options runtime "$APP"
fi
codesign --verify --deep --strict "$APP"
echo "✓ $APP"

if [ "${1:-}" = "test" ] || [ "${1:-}" = "install" ] || [ "${1:-}" = "dist" ]; then
  echo "→ 自测"
  T="$(mktemp -d)"
  ./build/ch-cli selftest "$T" | tail -1
  rm -rf "$T"
fi

if [ "${1:-}" = "install" ]; then
  DEST="/Applications/$NAME.app"
  pkill -x "$NAME" 2>/dev/null || true
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST"
  open "$DEST"
  echo "✓ 已安装到 $DEST 并启动（看菜单栏右上角的剪贴板图标）"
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
