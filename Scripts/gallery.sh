#!/bin/bash
# Render the isolated sample without showing a window or opening a real folder.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.cargo/bin:$PATH"
make engine
Scripts/swift.sh build -Xswiftc -DGALLERY
bin=$(Scripts/swift.sh build --show-bin-path)
cp Resources/Scene/{Dawn.png,Night.png,Lens.png,Moon.png,Dawn.mp4,Night.mp4} Resources/Tidekeep.icns "$bin/"
"$bin/Tidekeep" .build/gallery-images "$@"
echo "Screenshots are in .build/gallery-images/"
