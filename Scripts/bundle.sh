#!/bin/bash
# Package the current host architecture with a local ad-hoc sandbox signature.
set -euo pipefail
cd "$(dirname "$0")/.."
configuration=${CONFIGURATION:-release}
Scripts/swift.sh build -c "$configuration" --product Tidekeep
bin=$(Scripts/swift.sh build -c "$configuration" --show-bin-path)
# Keep the signed bundle out of iCloud and other File Provider locations.
# FinderInfo written by a sync provider invalidates strict code-sign checks.
bundle="$bin/Tidekeep.app"
mkdir -p dist
stage=$(mktemp -d "$bin/.package.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Tidekeep.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
if [[ "$configuration" == release ]]; then
    # Strip debug paths from the shipping copy, retaining the build product and dSYM.
    /usr/bin/strip -S -x -o "$app/Contents/MacOS/Tidekeep" "$bin/Tidekeep"
else
    cp -X "$bin/Tidekeep" "$app/Contents/MacOS/Tidekeep"
fi
cp Resources/Info.plist "$app/Contents/Info.plist"
cp -X Resources/Tidekeep.icns "$app/Contents/Resources/"
cp -X Resources/Scene/{Dawn.png,Night.png,Lens.png,Moon.png,Dawn.mp4,Night.mp4} "$app/Contents/Resources/"
Scripts/LicenseReport.py > "$app/Contents/Resources/ThirdPartyNotices.txt"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - --timestamp=none --options runtime \
    --entitlements Resources/Tidekeep.entitlements "$app"
codesign --verify --deep --strict "$app"
if [[ -e "$bundle" ]]; then
    mv "$bundle" "$stage/previous.app"
fi
mv "$app" "$bundle"
codesign --verify --deep --strict "$bundle"
ditto -c -k --norsrc --keepParent "$bundle" "$stage/Tidekeep.zip"
mv -f "$stage/Tidekeep.zip" dist/Tidekeep.zip
# A fresh symlink on every run can produce duplicate Finder entries inside a
# File Provider checkout. Keep an existing link when its destination is unchanged.
if [[ -L dist/Tidekeep.app ]]; then
    if [[ "$(readlink dist/Tidekeep.app)" != "$bundle" ]]; then
        ln -sfn "$bundle" dist/Tidekeep.app
    fi
elif [[ ! -e dist/Tidekeep.app ]]; then
    ln -s "$bundle" dist/Tidekeep.app
fi
echo "Built $bundle"
echo "Archive: dist/Tidekeep.zip"
