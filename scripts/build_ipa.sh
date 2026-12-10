#!/bin/bash
# Сборка IPA на Mac.
#   ./scripts/build_ipa.sh            — неподписанный IPA (для Sideloadly/AltStore)
#   TEAM_ID=XXXXXXXXXX ./scripts/build_ipa.sh signed — подписанный IPA (Development) через архив Xcode
set -euo pipefail
cd "$(dirname "$0")/.."

MODE="${1:-unsigned}"
rm -rf build Payload

if [ "$MODE" = "signed" ]; then
  : "${TEAM_ID:?Укажите TEAM_ID — идентификатор вашей команды Apple Developer}"
  xcodebuild -project GroqAI.xcodeproj -scheme GroqAI -configuration Release \
    -destination 'generic/platform=iOS' -archivePath build/GroqAI.xcarchive \
    DEVELOPMENT_TEAM="$TEAM_ID" -allowProvisioningUpdates archive
  cat > build/ExportOptions.plist <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>development</string>
  <key>teamID</key><string>${TEAM_ID}</string>
  <key>signingStyle</key><string>automatic</string>
</dict>
</plist>
EOF
  xcodebuild -exportArchive -archivePath build/GroqAI.xcarchive \
    -exportOptionsPlist build/ExportOptions.plist -exportPath build/export -allowProvisioningUpdates
  echo "Готово: build/export/GroqAI.ipa"
else
  xcodebuild -project GroqAI.xcodeproj -scheme GroqAI -configuration Release -sdk iphoneos \
    -destination 'generic/platform=iOS' -derivedDataPath build \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
  mkdir Payload
  cp -R build/Build/Products/Release-iphoneos/GroqAI.app Payload/
  zip -qry GroqAI-unsigned.ipa Payload
  rm -rf Payload
  echo "Готово: GroqAI-unsigned.ipa"
fi
