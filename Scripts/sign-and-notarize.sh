#!/bin/bash
set -euo pipefail

: "${DEVELOPER_ID_APPLICATION:?Set DEVELOPER_ID_APPLICATION}"
: "${NOTARY_KEYCHAIN_PROFILE:?Set NOTARY_KEYCHAIN_PROFILE}"

if [[ $# -ne 2 ]]; then
  echo "Usage: $0 '/path/to/Mac 游戏工具箱.app' output.dmg" >&2
  exit 2
fi

APP="$1"
DMG="$2"
HELPER="$APP/Contents/Library/LaunchServices/MacGameToolboxPrivilegedHelper"

APPDROP="$APP/Contents/Library/LoginItems/AppDropHelper.app"
test -x "$HELPER"
test -x "$APPDROP/Contents/MacOS/AppDropHelper"
xattr -cr "$APP"
xattr -d com.apple.FinderInfo "$APP" 2>/dev/null || true
xattr -d 'com.apple.fileprovider.fpfs#P' "$APP" 2>/dev/null || true
while IFS= read -r -d '' bundle; do
  codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APPLICATION" "$bundle"
done < <(find "$APP" -depth -type d -name '*.bundle' -print0)
codesign --force --options runtime --timestamp --identifier com.iven.macgametoolbox.appdrop.helper --sign "$DEVELOPER_ID_APPLICATION" "$APPDROP"
codesign --force --options runtime --timestamp --identifier com.iven.macgametoolbox.helper --sign "$DEVELOPER_ID_APPLICATION" "$HELPER"
for attempt in 1 2 3 4 5; do
  xattr -d com.apple.FinderInfo "$APP" 2>/dev/null || true
  xattr -d 'com.apple.fileprovider.fpfs#P' "$APP" 2>/dev/null || true
  if codesign --force --options runtime --timestamp --identifier com.iven.macgametoolbox --sign "$DEVELOPER_ID_APPLICATION" "$APP"; then break; fi
  [[ "$attempt" == 5 ]] && exit 1
  sleep 0.2
done
xattr -d com.apple.FinderInfo "$APP" 2>/dev/null || true
xattr -d 'com.apple.fileprovider.fpfs#P' "$APP" 2>/dev/null || true
for component in "$APPDROP" "$HELPER" "$APP"; do
  codesign --verify --deep --strict --all-architectures -R='anchor apple generic and certificate leaf[subject.OU] = "HP5WBFL9G3"' "$component"
done
"$(dirname "$0")/package-dmg.sh" "$APP" "$DMG"
codesign --force --timestamp --sign "$DEVELOPER_ID_APPLICATION" "$DMG"
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_KEYCHAIN_PROFILE" --wait
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature -v "$DMG"
