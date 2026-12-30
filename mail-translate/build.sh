#!/bin/bash
# 编译并打包 邮件翻译.app（主程序 + Mail 扩展）和命令行测试工具 mt-cli。
#   ./build.sh            只编译，产物在 build/
#   ./build.sh test       编译后跑自测：草稿不能被改写，样式不能影响转发
#   ./build.sh dist       编译、签名、提交苹果公证，产出可以发给别人的 dist/$NAME.zip
#                         （先运行一次 xcrun notarytool store-credentials notary 存好凭据）
#   ./build.sh install    编译后装到 /Applications 并向系统登记扩展
set -euo pipefail
cd "$(dirname "$0")"

NAME="MailTranslator"
APP="build/$NAME.app"
EXT="$APP/Contents/PlugIns/${NAME}Ext.appex"
TARGET="$(uname -m)-apple-macos26.0"
SWIFT=(xcrun swiftc -O -swift-version 5 -target "$TARGET" -suppress-warnings)

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$EXT/Contents/MacOS" "$EXT/Contents/Resources"

echo "→ 主程序"
"${SWIFT[@]}" -module-name "$NAME" -parse-as-library \
  Sources/Shared/*.swift Sources/App/*.swift -o "$APP/Contents/MacOS/$NAME"

echo "→ Mail 扩展"
"${SWIFT[@]}" -module-name "${NAME}Ext" -parse-as-library -application-extension \
  -Xlinker -e -Xlinker _NSExtensionMain \
  Sources/Shared/*.swift Sources/Ext/*.swift -o "$EXT/Contents/MacOS/${NAME}Ext"

echo "→ 命令行工具"
"${SWIFT[@]}" -module-name mtcli Sources/Shared/*.swift Sources/CLI/main.swift -o build/mt-cli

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

if [ "${1:-}" = "test" ]; then
  T="$(mktemp -d)"
  trap 'rm -rf "$T"' EXIT
  # 始终深色 + 手动翻译：不依赖语言包，普通邮件也一定会被改写。
  echo '{"darkMode":"on","trigger":"manual"}' > "$T/config.json"
  grep -v '^X-Uniform-Type-Identifier:' Tests/draft-html.eml > "$T/normal.eml"
  MT_HOME="$T" build/mt-cli Tests/draft-html.eml -o "$T/draft-out.eml" > "$T/draft.txt"
  MT_HOME="$T" build/mt-cli "$T/normal.eml" -o "$T/normal-out.eml" > "$T/normal.txt"
  if ! grep -q '^结果: 草稿$' "$T/draft.txt" || [ -e "$T/draft-out.eml" ]; then
    echo "✗ 草稿被改写了"; cat "$T/draft.txt"; exit 1
  fi
  if [ ! -e "$T/normal-out.eml" ]; then
    echo "✗ 同样内容的普通邮件没有被处理"; cat "$T/normal.txt"; exit 1
  fi
  # 转发时 Mail 会把样式块一起引用过去，所以规则必须都限定在本页，也不能有管整个页面的声明。
  MT_HOME="$T" build/mt-cli "$T/normal.eml" --html "$T/normal.html" > /dev/null
  if ! grep -q 'html\[data-mt-page=' "$T/normal.html" || grep -Eq ':root|<meta name="(supported-)?color-scheme' "$T/normal.html"; then
    echo "✗ 深色样式没有限定在本页，会跟着转发带出去"; exit 1
  fi
  echo "✓ 自测通过：草稿保持原样，普通邮件照常处理，深色样式只对本页生效"
fi

if [ "${1:-}" = "install" ]; then
  DEST="/Applications/$NAME.app"
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST"
  pluginkit -a "$DEST/Contents/PlugIns/${NAME}Ext.appex"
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
