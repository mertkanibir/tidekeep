#!/usr/bin/env python3
"""Observe index regeneration in a disposable macOS command-line project.

Run with a selected full Xcode installation. No project argument is accepted.
Everything created or moved by this script is inside a new temporary tree.
"""

import os
from pathlib import Path
import platform
import plistlib
import subprocess
import sys
import tempfile


NAME = "IndexProbe"
SOURCES = ["main"] + [f"Tide{i:02d}" for i in range(12)]


def make_project(root):
    folder = root / (NAME + ".xcodeproj")
    folder.mkdir()
    for i, stem in enumerate(SOURCES):
        source = root / (stem + ".swift")
        if stem == "main":
            text = "import Foundation\nprint(Tide01(value: 1).label)\n"
        elif stem == "Tide00":
            text = 'import SwiftUI\nstruct Tide00: View { var body: some View { Text("Synthetic fixture") } }\n'
        else:
            text = f"""import Foundation
struct {stem} {{
    let value: Int
    var label: String {{ String(value * {i}) }}
}}
"""
        source.write_text(text)

    objects = {}

    def add(isa, **properties):
        key = f"A{len(objects):023d}"
        objects[key] = dict(isa=isa, **properties)
        return key

    def config(**settings):
        debug = add("XCBuildConfiguration", name="Debug", buildSettings=settings)
        return add("XCConfigurationList", buildConfigurations=[debug],
                   defaultConfigurationIsVisible="0", defaultConfigurationName="Debug")

    refs = [add("PBXFileReference", lastKnownFileType="sourcecode.swift",
                path=stem + ".swift", sourceTree="<group>") for stem in SOURCES]
    files = [add("PBXBuildFile", fileRef=ref) for ref in refs]
    phase = add("PBXSourcesBuildPhase", buildActionMask="2147483647",
                files=files, runOnlyForDeploymentPostprocessing="0")
    tool = add("PBXFileReference", explicitFileType="compiled.mach-o.executable",
               includeInIndex="0", path=NAME, sourceTree="BUILT_PRODUCTS_DIR")
    products = add("PBXGroup", name="Products", children=[tool], sourceTree="<group>")
    group = add("PBXGroup", children=refs + [products], sourceTree="<group>")
    target_config = config(PRODUCT_NAME=NAME, SWIFT_VERSION="6.0",
                           SWIFT_OPTIMIZATION_LEVEL="-Onone", SWIFT_COMPILATION_MODE="singlefile")
    target = add("PBXNativeTarget", name=NAME, buildConfigurationList=target_config,
                 buildPhases=[phase], buildRules=[], dependencies=[], productName=NAME,
                 productReference=tool, productType="com.apple.product-type.tool")
    project_config = config(SDKROOT="macosx", MACOSX_DEPLOYMENT_TARGET="15.0",
                            CLANG_ENABLE_MODULES="YES", ENABLE_USER_SCRIPT_SANDBOXING="YES")
    project = add("PBXProject", buildConfigurationList=project_config,
                  compatibilityVersion="Xcode 14.0", developmentRegion="en", knownRegions=["en"],
                  mainGroup=group, productRefGroup=products, projectDirPath="", projectRoot="",
                  targets=[target])
    model = dict(archiveVersion="1", classes={}, objectVersion="56",
                 objects=objects, rootObject=project)
    (folder / "project.pbxproj").write_bytes(plistlib.dumps(model))


def observe(index, stage):
    if not index.exists():
        print(f"{stage:18}  index absent")
        return
    store = index / "DataStore" / "v5"
    if not (store / "units").is_dir() or not (store / "records").is_dir():
        raise RuntimeError("Unexpected index layout. Inspect the Xcode version before interpreting counts.")
    records = [f for f in (store / "records").glob("*/*") if f.is_file() and not f.name.startswith(".")]
    units = [f for f in (store / "units").iterdir() if f.is_file() and not f.name.startswith(".")]
    allocated = sum(f.stat().st_blocks * 512 for f in records + units)

    def project_files(files, suffix):
        return len({f.name.rsplit("-", 1)[0] for f in files} & {stem + suffix for stem in SOURCES})

    print(f"{stage:18}  {project_files(records, '.swift'):11d}  "
          f"{project_files(units, '.o'):9d}  {len(records) + len(units):11d}  "
          f"{allocated / 1048576:8.2f}")


def run(root):
    make_project(root)
    for name in ("home", "temp", "cache"):
        (root / name).mkdir()
    env = {
        "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
        "HOME": str(root / "home"),
        "CFFIXED_USER_HOME": str(root / "home"),
        "TMPDIR": str(root / "temp") + "/",
        "XDG_CACHE_HOME": str(root / "cache"),
    }
    if "DEVELOPER_DIR" in os.environ:
        env["DEVELOPER_DIR"] = os.environ["DEVELOPER_DIR"]
    subprocess.run(["/usr/bin/xcodebuild", "-version"], env=env, cwd=root, check=True)
    # This is a chosen fixture name, not a claim about Xcode's hashing algorithm.
    output = root / "DerivedData" / (NAME + "-abcdefghijklmnopqrstuvwxyz")
    index = output / "Index.noindex"

    def build(stage, *actions):
        command = [
            "/usr/bin/xcodebuild", "-jobs", "2", "-project", NAME + ".xcodeproj",
            "-scheme", NAME, "-destination", "platform=macOS,arch=" + platform.machine(),
            "-configuration", "Debug", "-derivedDataPath", str(output),
            "-clonedSourcePackagesDirPath", str(root / "cache" / "clones"),
            "-skipPackageUpdates", "-disableAutomaticPackageResolution",
            "-disablePackageRepositoryCache", "CODE_SIGNING_ALLOWED=NO",
            "CODE_SIGNING_REQUIRED=NO", "ONLY_ACTIVE_ARCH=YES", *actions,
        ]
        result = subprocess.run(command, cwd=root, env=env, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, text=True, timeout=300)
        if result.returncode:
            tail = result.stdout.replace(str(root), "<fixture>").splitlines()[-10:]
            raise RuntimeError("Fixture build failed\n" + "\n".join(tail))
        observe(index, stage)

    print(f"{'Build stage':18}  {'App records':>11}  {'App units':>9}  {'Index files':>11}  {'MiB':>8}")
    build("Initial", "build")
    if not index.is_dir() or index.resolve() != index:
        raise RuntimeError("No ordinary index in the synthetic DerivedData folder.")
    index.rename(root / "HeldIndex")
    build("No source changes", "build")
    with (root / "Tide11.swift").open("a") as f:
        f.write("extension Tide11 { func positive() -> Bool { value > 0 } }\n")
    build("One source edit", "build")
    build("Clean rebuild", "clean", "build")


if __name__ == "__main__":
    if sys.platform != "darwin" or len(sys.argv) != 1:
        sys.exit("Run on macOS without arguments. A full Xcode installation is required.")
    with tempfile.TemporaryDirectory(prefix="tidekeep-xcode-") as tmp:
        run(Path(tmp).resolve())
