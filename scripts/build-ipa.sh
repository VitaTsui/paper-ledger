#!/usr/bin/env bash
# 构建无签名 IPA（自签 / Sideloadly 安装用），产物：dist/PaperLedger-<版本>-unsigned.ipa
# 版本号只有一个来源：project.yml 的 MARKETING_VERSION。本地打包和 release 工作流都走这个脚本。
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(sed -n 's/^ *MARKETING_VERSION: *"\{0,1\}\([0-9.]*\)"\{0,1\}.*/\1/p' project.yml | head -1)
[ -n "$VERSION" ] || { echo "没能从 project.yml 读到 MARKETING_VERSION" >&2; exit 1; }

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

xcodegen generate
xcodebuild -project PaperLedger.xcodeproj -scheme PaperLedger -configuration Release -sdk iphoneos \
  -derivedDataPath "$WORK/dd" CODE_SIGNING_ALLOWED=NO build | tail -3

mkdir -p "$WORK/pkg/Payload" dist
cp -R "$WORK/dd/Build/Products/Release-iphoneos/PaperLedger.app" "$WORK/pkg/Payload/"
(cd "$WORK/pkg" && zip -qr ../out.ipa Payload)
rm -f dist/*.ipa
mv "$WORK/out.ipa" "dist/PaperLedger-$VERSION-unsigned.ipa"
echo "dist/PaperLedger-$VERSION-unsigned.ipa"
