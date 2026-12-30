#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:---local}"
flags=(CODE_SIGN_IDENTITY=-)
case "$mode" in
  --local) ;;
  --release)
    : "${LSO_TEAM_ID:?Specify the confirmed LSO team ID}" "${LSO_APPLICATION_IDENTITY:?Specify the full Developer ID Application identity}"
    [[ "$LSO_TEAM_ID" =~ ^[A-Z0-9]{10}$ && "$LSO_APPLICATION_IDENTITY" == "Developer ID Application: "*" ($LSO_TEAM_ID)" ]] || {
      echo "Application signing identity must match the LSO team." >&2
      exit 1
    }
    flags=("DEVELOPMENT_TEAM=$LSO_TEAM_ID" "CODE_SIGN_IDENTITY=$LSO_APPLICATION_IDENTITY"
           "HOTMODEL_GROUP=$LSO_TEAM_ID.com.allengeer.hotmodel" "OTHER_CODE_SIGN_FLAGS=--timestamp")
    ;;
  *) echo "Use --local or --release." >&2; exit 2 ;;
esac
xcodegen generate
xcodebuild -project HotModel.xcodeproj -scheme HotModel -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData "${flags[@]}" build
app=build/DerivedData/Build/Products/Release/HotModel.app
codesign --verify --strict --deep --verbose=2 "$app"
if [[ "$mode" == --release ]]; then
  for bundle in "$app" "$app/Contents/PlugIns/HotModelWidget.appex"; do
    details=$(codesign -dv --verbose=4 "$bundle" 2>&1)
    grep -Fxq "TeamIdentifier=$LSO_TEAM_ID" <<< "$details"
    grep -Fxq "Authority=$LSO_APPLICATION_IDENTITY" <<< "$details"
    group=$(codesign -d --entitlements - "$bundle" 2>/dev/null | /usr/libexec/PlistBuddy -c 'Print :com.apple.security.application-groups:0' /dev/stdin)
    [[ "$group" == "$LSO_TEAM_ID.com.allengeer.hotmodel" ]]
  done
fi
rm -rf build/HotModel.app
ditto "$app" build/HotModel.app
