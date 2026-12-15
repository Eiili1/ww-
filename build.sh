#!/bin/bash
# GitHub 云端 macOS 打包：无签名编译 + ad-hoc 签名导出未签名 IPA，
# 供 AltStore/SideStore 等侧载工具用免费 Apple ID 重签安装。
# 如需正式签名，把证书放 GitHub Secrets（CERT_P12_BASE64 / CERT_PASSWORD /
# PROVISION_BASE64），不要把 .p12 提交进仓库。
set -euo pipefail
cd "$(dirname "$0")"

brew list xcodegen >/dev/null 2>&1 || brew install xcodegen
xcodegen generate

xcodebuild -project WCar.xcodeproj -scheme WCar -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath build/WCar.xcarchive archive \
  CODE_SIGNING_ALLOWED=NO

mkdir -p build/Payload
cp -R build/WCar.xcarchive/Products/Applications/WCar.app build/Payload/
# ad-hoc 签名（侧载工具会重签；App Group entitlement 在免费签名下可能被剥离，
# 小组件数据共享届时失效，App 本体不受影响）
codesign --force --deep --sign - build/Payload/WCar.app || true
cd build && zip -qry WCar.ipa Payload && cd ..
echo "IPA: build/WCar.ipa"

mkdir -p out && cp build/WCar.ipa out/
