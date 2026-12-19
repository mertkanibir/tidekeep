#!/bin/bash
# Package the current host architecture with a local ad-hoc sandbox signature.
set -euo pipefail
cd "$(dirname "$0")/.."
configuration=${CONFIGURATION:-release}
Scripts/swift.sh build -c "$configuration" --product Tidekeep
bin=$(Scripts/swift.sh build -c "$configuration" --show-bin-path)
bundle="dist/Tidekeep.app"
mkdir -p dist
stage=$(mktemp -d "${TMPDIR:-/tmp}/Tidekeep.package.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Tidekeep.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
cp "$bin/Tidekeep" "$app/Contents/MacOS/Tidekeep"
cp Resources/Info.plist "$app/Contents/Info.plist"
if [[ -f Resources/Tidekeep.icns ]]; then
    cp Resources/Tidekeep.icns "$app/Contents/Resources/"
fi
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - --timestamp=none --options runtime \
    --entitlements Resources/Tidekeep.entitlements "$app"
codesign --verify --deep --strict "$app"
if [[ -e "$bundle" ]]; then
    mv "$bundle" "$stage/previous.app"
fi
mv "$app" "$bundle"
echo "Built $bundle"
