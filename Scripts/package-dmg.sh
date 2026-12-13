#!/bin/bash
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "Usage: $0 '/path/to/Mac 游戏工具箱.app' output.dmg" >&2
  exit 2
fi

APP="$1"
OUTPUT="$2"
[[ "$(basename "$APP")" == "Mac 游戏工具箱.app" ]] || { echo "Unexpected application name" >&2; exit 1; }
test -x "$APP/Contents/Library/LaunchServices/MacGameToolboxPrivilegedHelper"
test -x "$APP/Contents/Library/LoginItems/AppDropHelper.app/Contents/MacOS/AppDropHelper"
STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT

COPYFILE_DISABLE=1 ditto --norsrc --noextattr "$APP" "$STAGING/$(basename "$APP")"
codesign --verify --deep --strict --all-architectures "$STAGING/$(basename "$APP")"
ln -s /Applications "$STAGING/Applications"
hdiutil create -volname "Mac 游戏工具箱" -srcfolder "$STAGING" -ov -format UDZO "$OUTPUT"
