#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release --product meatproxy
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
contents="$temp/meatproxy.app/Contents"
mkdir -p "$contents"/{MacOS,Resources} "$temp/AppIcon.iconset" dist
swift Scripts/Artwork.swift "$temp/AppIcon.iconset"
iconutil --convert icns "$temp/AppIcon.iconset" --output "$contents/Resources/AppIcon.icns"
cp Info.plist "$contents/"
cp "$(swift build -c release --show-bin-path)/meatproxy" "$contents/MacOS/"
codesign --force --sign "${SIGN_AS:--}" "$temp/meatproxy.app"
codesign --verify --strict "$temp/meatproxy.app"
if [ -e dist/meatproxy.app ]; then
    mv dist/meatproxy.app "dist/previous-$(date +%s)-$$.app"
fi
cp -RX "$temp/meatproxy.app" dist/
codesign --verify --strict dist/meatproxy.app
echo "Built dist/meatproxy.app"
