#!/bin/bash
# Optional local video of the synthetic sample only. No screen capture or microphone.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v ffmpeg >/dev/null; then
    echo "The optional motion preview needs FFmpeg with libx264." >&2
    exit 1
fi
export TIDEKEEP_FFMPEG=$(command -v ffmpeg)
Scripts/gallery.sh --tour
echo "Watch .build/gallery-images/Tidekeep.mp4"
