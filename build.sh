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
# iCloud Drive can add Finder metadata immediately after copying to Documents.
# Verify the same metadata-free copy used when installing to Applications.
if ! codesign --verify --strict dist/meatproxy.app 2>"$temp/verify.log"; then
    if ! grep -q "resource fork, Finder information" "$temp/verify.log"; then
        cat "$temp/verify.log" >&2
        exit 1
    fi
    mkdir "$temp/check"
    cp -RX dist/meatproxy.app "$temp/check/"
    codesign --verify --strict "$temp/check/meatproxy.app"
    echo "Finder metadata detected. Install using cp -RX as described in README.md."
fi
echo "Built dist/meatproxy.app"
