#!/bin/bash
# Optional maintainer render. Both loops are bundled for an offline Mac build.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/water
xcrun clang++ -std=c++17 -O3 -ffast-math Scripts/Water.cpp -o .build/water/ocean
for name in Dawn Night; do
    night=0
    if [[ $name == Night ]]; then night=1; fi
    ffmpeg -v error -y -i "Resources/Scene/$name.png" -pix_fmt rgb24 -f rawvideo .build/water/plate.rgb
    .build/water/ocean "$night" <.build/water/plate.rgb | ffmpeg -v error -y \
        -f rawvideo -pixel_format rgb24 -video_size 1536x1024 -framerate 24 -i pipe:0 \
        -vf 'scale=in_range=full:out_range=tv:out_color_matrix=bt709,format=yuv420p' \
        -colorspace bt709 -color_primaries bt709 -color_trc bt709 \
        -an -c:v libx264 -threads 3 -crf 15 -preset medium -movflags +faststart \
        ".build/water/$name.mp4"
    cp ".build/water/$name.mp4" "Resources/Scene/$name.mp4"
done
