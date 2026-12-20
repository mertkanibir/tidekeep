#!/usr/bin/env python3
"""Decode the illustrated sample walkthrough. Never records the user's screen."""

import argparse
import json
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
FRAMES = 1932
FPS = 60


def require(ok, path, reason):
    if not ok:
        raise SystemExit(f"{path.name} failed. {reason}")


def inspect(path):
    details = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-show_streams", "-of", "json", str(path)
    ]))
    streams = details["streams"]
    require(len(streams) == 1, path, "Expected one silent video stream.")
    video = streams[0]
    require(video["codec_name"] == "h264" and video["pix_fmt"] == "yuv420p",
            path, "Expected 4:2:0 H.264 video.")
    require((video["width"], video["height"]) == (1536, 1024),
            path, "The demo uses the 3:2 workspace at 1536 × 1024.")
    require(video["avg_frame_rate"] == f"{FPS}/1" and int(video["nb_frames"]) == FRAMES,
            path, f"Expected {FRAMES} frames at {FPS} fps.")
    # Decode the left side of the scene to check motion without counting page
    # transitions or changing text in the work surface as ambient animation.
    stride = 128 * 128
    samples = subprocess.check_output([
        "ffmpeg", "-v", "error", "-xerror", "-i", str(path),
        "-vf", "crop=576:1024:0:0,scale=128:128:flags=area", "-pix_fmt", "gray",
        "-fps_mode", "passthrough", "-f", "rawvideo", "pipe:1",
    ])
    require(len(samples) == FRAMES * stride, path, "Incomplete decode.")
    frames = [samples[i:i + stride] for i in range(0, len(samples), stride)]
    for i in range(0, FRAMES - 6, 6):
        require(frames[i] != frames[i+6], path, f"The coast stalled near frame {i}.")
    day = sum(frames[0]) / stride
    night = sum(frames[-1]) / stride
    require(day - night > 10, path, "Expected the scene to move from day to night.")
    print(f"Decoded {FRAMES} frames at {FPS} fps. Both palettes and continuous coast motion verified.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tour", type=Path, default=ROOT / "Docs/Tidekeep.mp4",
                        help="inspect a new render before replacing the sample movie")
    inspect(parser.parse_args().tour)


if __name__ == "__main__":
    main()
