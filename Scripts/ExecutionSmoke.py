#!/usr/bin/env python3
"""Exercise a sandboxed Open Document grant against an empty temporary folder."""

import argparse
import os
import plistlib
import subprocess
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


def run(*command):
    subprocess.run(command, cwd=REPO, check=True)


def probe(workspace):
    app = workspace / "TidekeepProbe.app"
    executable = app / "Contents" / "MacOS" / "TidekeepProbe"
    executable.parent.mkdir(parents=True)
    root = workspace / "SyntheticWorkspace"
    root.mkdir(mode=0o700)
    info = {
        "CFBundleIdentifier": "org.tidekeep.generated-probe",
        "CFBundleName": "TidekeepProbe",
        "CFBundleExecutable": "TidekeepProbe",
        "CFBundlePackageType": "APPL",
        "CFBundleVersion": "1",
        "LSBackgroundOnly": True,
        "NSPrincipalClass": "NSApplication",
        "GeneratedRoot": str(root),
        "CFBundleDocumentTypes": [{
            "CFBundleTypeName": "Synthetic workspace",
            "CFBundleTypeRole": "Viewer",
            "LSHandlerRank": "None",
            "LSItemContentTypes": ["public.folder"],
        }],
    }
    (app / "Contents" / "Info.plist").write_bytes(plistlib.dumps(info))
    run(
        "swiftc", "-swift-version", "6", "-parse-as-library", "-I", "Sources/CTideEngine",
        "-L", "Engine/target/release", "-ltide_engine", "-module-name", "ExecutionSandbox",
        *sorted((REPO / "Sources/TideCore").glob("*.swift")),
        "Tests/ExecutionSandbox/Probe.swift", "-o", executable,
    )
    run(
        "codesign", "--force", "--sign", "-", "--timestamp=none", "--options", "runtime",
        "--entitlements", "Resources/Tidekeep.entitlements", app,
    )
    run("codesign", "--verify", "--deep", "--strict", app)
    out, err = workspace / "summary.txt", workspace / "errors.txt"
    # Launch Services grants exactly this new folder to a background-only app.
    # open does not propagate the probe's exit status. Require its final marker.
    subprocess.run(
        ["open", "-g", "-n", "-W", "--stdout", out, "--stderr", err, "-a", app, root],
        check=True, timeout=60,
    )
    summary = out.read_text() if out.exists() else ""
    print(summary, end="")
    if not summary.endswith("PASS\n"):
        if err.exists():
            print(err.read_text())
        raise SystemExit("The sandbox probe did not complete.")


def main():
    argparse.ArgumentParser(description=__doc__).parse_args()
    if os.geteuid() == 0:
        raise SystemExit("Run the probe as a regular user in a logged-in macOS desktop session.")
    os.environ["PATH"] = str(Path.home() / ".cargo/bin") + os.pathsep + os.environ["PATH"]
    run("make", "engine")
    temp = subprocess.check_output(["getconf", "DARWIN_USER_TEMP_DIR"], text=True).strip()
    with tempfile.TemporaryDirectory(prefix="tidekeep-smoke-", dir=temp) as workspace:
        probe(Path(workspace).resolve())


if __name__ == "__main__":
    main()
