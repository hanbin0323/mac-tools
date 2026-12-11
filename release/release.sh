#!/bin/bash
# 统一的出包流程：编译 → Developer ID 签名 → 苹果公证 → 做成"拖进应用程序"的安装盘 → 安装盘再公证
# → 放进 ~/mac-tools/release/ 和博客的下载目录。
#
#   ~/mac-tools/release/release.sh <项目文件夹>      例如  ~/mac-tools/release/release.sh ~/mac-tools/clipboard-history
#
# 项目需要满足：
#   · 有 build.sh，支持 `./build.sh dist`，产出已公证的 build/<NAME>.app（NAME 在 build.sh 里用 NAME="..." 定义）
#   · 有 Resources/App-Info.plist（从里面读中文显示名）
#   · 项目根目录有一份 安装说明.txt（会放进安装盘）
# 需要钥匙串里有 Developer ID Application 证书和名为 notary 的公证凭据。
# 设 SKIP_BLOG=1 可以不往博客目录里放。
#
# 这个脚本只把安装盘放进博客的 public/downloads/，不会发布博客。
# 发布要按 ~/hanbin-life-site/AGENTS.md 的「发布流程」做（先比对、再上传、再比对）。
set -euo pipefail
PROJ="$(cd "${1:?用法: release.sh <项目文件夹>}" && pwd)"
HERE="$(cd "$(dirname "$0")" && pwd)"
BLOG="$HOME/hanbin-life-site"

NAME="$(sed -n 's/^NAME="\(.*\)"$/\1/p' "$PROJ/build.sh" | head -1)"
[ -n "$NAME" ] || { echo "✗ 在 $PROJ/build.sh 里找不到 NAME=\"...\""; exit 1; }
DISPLAY_NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$PROJ/Resources/App-Info.plist")"
GUIDE="$PROJ/安装说明.txt"
[ -f "$GUIDE" ] || { echo "✗ 缺少 $GUIDE（给使用者看的安装说明，会放进安装盘）"; exit 1; }
grep -q '"dist"' "$PROJ/build.sh" || { echo "✗ $PROJ/build.sh 不支持 dist（参照 ~/mac-tools/clipboard-history/build.sh）"; exit 1; }

echo "══ ${DISPLAY_NAME}（${NAME}）"
echo "── 1/3 编译、签名、公证 app"
( cd "$PROJ" && ./build.sh dist )

echo "── 2/3 做安装盘并公证"
OUT="$HERE/$DISPLAY_NAME.dmg"
"$HERE/dmg-tools/make-dmg.sh" "$PROJ/build/$NAME.app" "$DISPLAY_NAME" "$GUIDE" "$OUT"
xcrun stapler validate "$OUT" >/dev/null
spctl --assess --type open --context context:primary-signature "$OUT"

echo "── 3/3 放进博客的下载目录"
if [ -n "${SKIP_BLOG:-}" ]; then
  echo "（已跳过）"
else
  cp "$OUT" "$BLOG/public/downloads/$NAME.dmg"
  cmp "$OUT" "$BLOG/public/downloads/$NAME.dmg"
  echo "✓ $BLOG/public/downloads/$NAME.dmg"
  if grep -q "\"$NAME.dmg\"" "$BLOG/src/data/software.json"; then
    echo "  博客的软件列表里已有这一项（有新功能的话记得更新介绍和 updatedDate）"
  else
    echo "  ⚠ 博客的软件列表里还没有这一项：在 $BLOG/src/data/software.json 的 items 里加一条，file 填 \"$NAME.dmg\""
  fi
  echo "  接下来按 $BLOG/AGENTS.md 的「发布流程」发布博客"
fi
echo "✓ 安装盘：$OUT"
