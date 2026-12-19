#!/usr/bin/env python3
"""Check the local water loops and optional tour without capturing a screen."""

import argparse
import json
from pathlib import Path
from statistics import median
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def require(ok, path, reason):
    if not ok:
        raise SystemExit(f"{path.name} failed. {reason}")


def inspect(path, frames):
    details = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-show_streams", "-of", "json", str(path)
    ]))
    streams = details["streams"]
    require(len(streams) == 1, path, "Expected one silent video stream.")
    video = streams[0]
    require(video["codec_name"] == "h264" and video["pix_fmt"] == "yuv420p",
            path, "Expected 4:2:0 H.264 video.")
    require((video["width"], video["height"]) == (1536, 1024),
            path, "The video must match the full water plate.")
    require(video["avg_frame_rate"] == "24/1" and int(video["nb_frames"]) == frames,
            path, f"Expected {frames} frames at 24 fps.")
    # Work only with coarse luminance samples in memory. Check every decoded
    # frame, including the join from the last frame back to the first.
    stride = 192 * 128
    samples = subprocess.check_output([
        "ffmpeg", "-v", "error", "-xerror", "-i", str(path),
        "-vf", "scale=192:128:flags=area", "-pix_fmt", "gray",
        "-fps_mode", "passthrough", "-f", "rawvideo", "pipe:1",
    ])
    require(len(samples) == frames * stride, path, "Incomplete decode.")
    return [samples[i:i + stride] for i in range(0, len(samples), stride)]


def difference(left, right):
    return sum(abs(a - b) for a, b in zip(left, right)) / len(left)


def check_loop(name):
    path = ROOT / "Resources" / "Scene" / (name + ".mp4")
    frames = inspect(path, 288)
    steps = [difference(a, b) for a, b in zip(frames, frames[1:])]
    seam = difference(frames[-1], frames[0])
    require(min(steps) > 0, path, "Adjacent water frames are identical.")
    require(seam <= 2 * sorted(steps)[int(0.95 * len(steps))], path,
            "The loop boundary changes much more than a typical frame.")
    print(f"{name}: 288 frames. Median luminance change {median(steps):.3f}, join {seam:.3f}.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tour", type=Path, help="also decode this sample walkthrough")
    options = parser.parse_args()
    for name in ("Dawn", "Night"):
        check_loop(name)
    if options.tour:
        frames = inspect(options.tour, 772)
        require(difference(frames[0], frames[-1]) > 10, options.tour,
                "Expected a transition from day to night.")
        print("Tour: 772 frames. Day and night endpoints verified.")


if __name__ == "__main__":
    main()
