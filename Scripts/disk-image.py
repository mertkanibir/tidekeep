#!/usr/bin/env python3
"""Build and verify an optional Finder disk image from the verified local ZIP."""

import argparse
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile

import dmgbuild
from ds_store import DSStore

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist"
ZIP = DIST / "Tidekeep.zip"
DMG = DIST / "Tidekeep.dmg"
LOCATIONS = {"Tidekeep.app": (182, 263), "Applications": (518, 263)}
BACKGROUND = ROOT / ".build/gallery-images/Installer.png"


def run(*args):
    subprocess.run(args, cwd=ROOT, check=True)


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def verify(image):
    """Mount only the locally generated image. Inspect without launching it."""
    run("/usr/bin/hdiutil", "verify", "-quiet", image)
    mount = Path(tempfile.mkdtemp(prefix="tidekeep-image-check-")).resolve()
    try:
        run("/usr/bin/hdiutil", "attach", "-quiet", "-readonly", "-nobrowse",
            "-noautoopen", "-mountpoint", mount, image)
        try:
            require(os.path.ismount(mount), "No volume at the private verification point")
            require(os.statvfs(mount).f_flag & os.ST_RDONLY, "Expected a read-only volume")
            names = {p.name for p in mount.iterdir() if not p.name.startswith(".")}
            require(names == set(LOCATIONS), "Unexpected visible install items")
            link = mount / "Applications"
            require(link.is_symlink() and os.readlink(link) == "/Applications",
                    "Invalid Applications shortcut")
            app = mount / "Tidekeep.app"
            require(app.is_dir() and not app.is_symlink(), "Invalid application")
            run("/usr/bin/codesign", "--verify", "--strict", "--deep", app)
            with zipfile.ZipFile(ZIP) as archive:
                expected = {i.filename: archive.read(i) for i in archive.infolist() if not i.is_dir()}
            actual = {}
            for p in app.rglob("*"):
                require(not p.is_symlink(), "Unexpected link within app")
                if p.is_file():
                    actual[p.relative_to(mount).as_posix()] = p.read_bytes()
            require(actual == expected, "Application differs from the verified ZIP")
            require((mount / ".background.tiff").is_file(), "Missing Finder artwork")
            require((mount / ".VolumeIcon.icns").read_bytes() == (ROOT / "Resources/Tidekeep.icns").read_bytes(),
                    "Wrong volume icon")
            data = (mount / ".DS_Store").read_bytes()
            # The background alias should point inside this mounted volume.
            # Local paths have no place in the Finder layout.
            for prefix in ["/Users/", "/private/var/folders/", "/private/tmp/"]:
                for encoding in ("utf-8", "utf-16-le", "utf-16-be"):
                    require(prefix.encode(encoding) not in data, "Local path in Finder layout")
            with DSStore.open(str(mount / ".DS_Store"), "r") as store:
                for name, position in LOCATIONS.items():
                    require(tuple(store[name]["Iloc"]) == position, "Unexpected icon layout")
                options = store["."]["icvp"]
                require(options["iconSize"] == 110 and options["backgroundType"] == 2,
                        "Invalid Finder view options")
                require("backgroundImageAlias" in options, "Missing artwork reference")
            print("Verified read-only disk image, Finder metadata and all signed files against the ZIP.")
        finally:
            run("/usr/bin/hdiutil", "detach", "-quiet", mount)
    finally:
        # Never recurse through a mount point, even if attaching or detaching fails.
        if mount.is_dir() and not os.path.ismount(mount):
            mount.rmdir()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--verify-only", action="store_true", help="check the existing local image")
    options = parser.parse_args()
    if not options.verify_only:
        run("make", "app")
    run("Scripts/release-check.sh", ZIP)
    if options.verify_only:
        verify(DMG)
    else:
        run("Scripts/gallery.sh", "--installer")
        with tempfile.TemporaryDirectory(prefix="tidekeep-pack-") as temp:
            root = Path(temp)
            image = root / "Tidekeep.dmg"
            run("/usr/bin/ditto", "-x", "-k", ZIP, root)
            settings = {
                "files": [str(root / "Tidekeep.app")],
                "icon": str(ROOT / "Resources/Tidekeep.icns"),
                "symlinks": {"Applications": "/Applications"},
                "icon_locations": LOCATIONS,
                "background": str(BACKGROUND),
                "window_rect": ((170, 130), (700, 434)),
                "icon_size": 110,
                "text_size": 14,
                "format": "UDZO",
                "filesystem": "HFS+",
                "default_view": "icon-view",
            }
            dmgbuild.build_dmg(str(image), "Tidekeep", settings=settings)
            verify(image)
            DIST.mkdir(exist_ok=True)
            with tempfile.NamedTemporaryFile(dir=DIST, prefix=".image-", delete=False) as staging:
                staged = Path(staging.name)
                try:
                    with image.open("rb") as source:
                        shutil.copyfileobj(source, staging)
                    staging.flush()
                    os.fsync(staging.fileno())
                    os.replace(staged, DMG)
                finally:
                    staged.unlink(missing_ok=True)
    print("DMG SHA-256", hashlib.sha256(DMG.read_bytes()).hexdigest())


if __name__ == "__main__":
    main()
