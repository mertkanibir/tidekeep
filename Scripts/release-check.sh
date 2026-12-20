#!/bin/sh
# Check a local release without opening the app or looking through user folders.
set -eu
umask 077
root=$(CDPATH= cd -P "$(dirname "$0")/.." && pwd)
exec /usr/bin/python3 -I - "$root" "$@" <<'PY'
import argparse
import hashlib
import io
import os
from pathlib import Path
import plistlib
import re
import stat
import subprocess
import sys
import tempfile
import zipfile
from xml.parsers.expat import ExpatError

REPO = Path(sys.argv[1])
APP = "Tidekeep.app"
CONTENTS = APP + "/Contents/"
BINARY = CONTENTS + "MacOS/Tidekeep"
INFO = CONTENTS + "Info.plist"
ICON = CONTENTS + "Resources/Tidekeep.icns"
NOTICES = CONTENTS + "Resources/ThirdPartyNotices.txt"
FILES = {BINARY, INFO, ICON, NOTICES, CONTENTS + "_CodeSignature/CodeResources"}
DIRS = {APP + "/", CONTENTS, CONTENTS + "MacOS/", CONTENTS + "Resources/",
        CONTENTS + "_CodeSignature/"}
IDENTIFIER = "com.mertkanibir.tidekeep"
GRANTS = {"com.apple.security.app-sandbox": True,
          "com.apple.security.files.user-selected.read-write": True}
MAX_BYTES = 64 * 1024 * 1024
PRIVATE_PATH = re.compile(rb"/(?:Users|home|Volumes|(?:private/)?var/folders|(?:private/)?tmp)/")
SECRET = re.compile(
    rb"-----BEGIN (?:[A-Z0-9 ]+ )?PRIVATE KEY-----|(?:AKIA|ASIA)[A-Z0-9]{16}"
    rb"|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,}"
    rb"|xox[baprs]-[A-Za-z0-9-]{10,}|sk-(?:proj-)?[A-Za-z0-9_-]{20,}"
    rb"|(?i:(?:password|api[_-]?key|client[_-]?secret|access[_-]?token)"
    rb"""['"]?\s*[:=]\s*['"]?[^\s<>'"]{6,}|authorization:\s*bearer\s+\S{8,})"""
)


class Failure(Exception):
    pass


def require(condition, reason):
    if not condition:
        raise Failure(reason)


def run(*command, cwd=None, error=None):
    # Keep private paths and rejected payloads out of check logs.
    result = subprocess.run(command, cwd=cwd, capture_output=True)
    require(result.returncode == 0, error or f"{Path(command[0]).name} {command[1]} failed")
    return result


def clean_build(work):
    source = work / "source"
    source.mkdir()
    commit = run("/usr/bin/git", "rev-parse", "--verify", "HEAD", cwd=REPO).stdout.decode().strip()
    print(f"Exporting committed source {commit[:12]} for an offline build.", flush=True)
    archive = work / "source.tar"
    run("/usr/bin/git", "archive", "--format=tar", "-o", archive, commit, cwd=REPO)
    run("/usr/bin/tar", "-xf", archive, "-C", source)
    env = os.environ.copy()
    for key in ("CARGO_TARGET_DIR", "CARGO_BUILD_TARGET_DIR", "MAKEFLAGS", "MAKEFILES", "MFLAGS"):
        env.pop(key, None)
    env.update(TIDEKEEP_SCRATCH=str(work / "swift"), CARGO_NET_OFFLINE="true",
               CARGO_TARGET_DIR=str(source / "Engine/target"), CONFIGURATION="release")
    for target in ("check", "app"):
        print(f"Running make {target} in the temporary checkout…", flush=True)
        result = subprocess.run(["/usr/bin/make", target], cwd=source, env=env,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        if result.returncode:
            # Surface the failing test or toolchain diagnostic without retaining a build log.
            # A later passing suite can displace the only useful diagnostic.
            # Keep the failing test names before the tail, with the same redaction.
            lines = result.stdout.splitlines()
            errors = [line[:600] for line in lines[:-25]
                      if any(key in line for key in (b"recorded an issue", b"failed after",
                                                     b"error:", b"... FAILED"))]
            tail = b"\n".join(errors[:12] + lines[-25:])
            for prefix in (work, REPO, Path.home()):
                tail = tail.replace(os.fsencode(prefix), b"<local>")
            if not SECRET.search(tail) and not PRIVATE_PATH.search(tail):
                print(tail.decode(errors="replace"), file=sys.stderr)
            raise Failure(f"clean make {target} failed")
        if target == "check":
            rust = re.findall(rb"test result: ok\. (\d+) passed", result.stdout)
            swift = re.findall(rb"Test run with (\d+) tests? .*passed", result.stdout)
            if rust and swift:
                print(f"Passed {sum(map(int, rust))} Rust and {sum(map(int, swift))} Swift tests.")
    return source


def screen(data):
    # Also catch plain paths and keys in UTF-16 strings and binary plist values.
    text = data.replace(b"\x00", b"")
    require(not PRIVATE_PATH.search(text), "private build path detected")
    require(not SECRET.search(text), "possible credential detected")


def extract(raw, work):
    # Only write known files from a bounded snapshot. Never follow archive names or links.
    require(len(raw) <= MAX_BYTES, "ZIP exceeds the local release size limit")
    screen(raw)  # ZIP metadata is not covered by the app's code signature.
    with zipfile.ZipFile(io.BytesIO(raw)) as archive:
        members = archive.infolist()
        names = {entry.orig_filename for entry in members}
        require(len(names) == len(members) and names == FILES | DIRS, "unexpected ZIP layout")
        require(not archive.comment and not any(m.comment for m in members), "unexpected ZIP comments")
        require(sum(m.file_size for m in members) <= MAX_BYTES, "unpacked release too large")
        for entry in members:
            mode = entry.external_attr >> 16
            directory = entry.filename in DIRS
            expected = stat.S_ISDIR(mode) if directory else stat.S_ISREG(mode)
            require(expected and not mode & 0o7022 and not entry.flag_bits & 1,
                    "unsafe ZIP member type or permissions")
            executable = directory or entry.filename == BINARY
            owner = 0o700 if executable else 0o600
            require(mode & 0o700 == owner and (executable or not mode & 0o111),
                    "invalid owner or executable permissions")
            if directory:
                require(entry.file_size == 0 and not archive.read(entry), "invalid directory")
            else:
                require(entry.file_size > 0, "empty release file")
        for name in sorted(FILES):
            data = archive.read(name)  # Also checks the local header and CRC.
            screen(data)
            destination = work / name
            destination.parent.mkdir(parents=True, exist_ok=True)
            destination.write_bytes(data)
            destination.chmod(0o700 if name == BINARY else 0o600)


def verify_signature(work):
    app = work / APP
    run("/usr/bin/codesign", "--verify", "--deep", "--strict", "--all-architectures", app)
    detail = run("/usr/bin/codesign", "--display", "--verbose=4", app).stderr.decode()
    require(f"Identifier={IDENTIFIER}" in detail.splitlines(), "wrong signing identifier")
    require("Signature=adhoc" in detail.splitlines() and
            re.search(r"^CodeDirectory .*flags=\w+\([^)]*\bruntime\b", detail, re.M),
            "expected a local ad-hoc signature with hardened runtime")
    signed = run("/usr/bin/codesign", "--display", "--entitlements", "-", "--xml", app).stdout
    grants = plistlib.loads(signed)
    require(grants == GRANTS and all(v is True for v in grants.values()), "unexpected entitlements")


def verify_contents(work, source):
    resources = source / "Resources"
    info = plistlib.loads((work / INFO).read_bytes())
    expected = dict(CFBundleIdentifier=IDENTIFIER, CFBundleExecutable="Tidekeep",
                    CFBundlePackageType="APPL", CFBundleIconFile="Tidekeep",
                    LSMinimumSystemVersion="15.0")
    require(isinstance(info, dict) and all(info.get(k) == v for k, v in expected.items()),
            "unexpected bundle metadata")
    require(info == plistlib.loads((resources / "Info.plist").read_bytes()), "stale Info.plist")
    require(plistlib.loads((resources / "Tidekeep.entitlements").read_bytes()) == GRANTS,
            "unreviewed entitlement source")
    require((work / ICON).read_bytes() == (resources / "Tidekeep.icns").read_bytes(), "stale app icon")
    iconset = work / "decoded.iconset"
    run("/usr/bin/iconutil", "-c", "iconset", "-o", iconset, work / ICON)
    for size in (16, 32, 128, 256, 512):
        for scale in ("", "@2x"):
            require((iconset / f"icon_{size}x{size}{scale}.png").is_file(), "missing app icon size")
    notices = run("/usr/bin/python3", "-I", source / "Scripts/LicenseReport.py", cwd=source,
                  error="offline notice generation failed. Check Scripts/LicenseReport.py").stdout
    require(notices and (work / NOTICES).read_bytes() == notices, "stale dependency notices")
    binary = work / BINARY
    arch = run("/usr/bin/lipo", "-archs", binary).stdout.decode().strip()
    require(arch in ("arm64", "x86_64"), "expected a single supported Mac architecture")
    build = run("/usr/bin/vtool", "-show-build", binary).stdout.decode()
    require(re.search(r"^\s*platform\s+MACOS\s*$", build, re.M)
            and re.search(r"^\s*minos\s+15\.0(?:\.0)?\s*$", build, re.M),
            "expected a macOS 15.0 deployment target")
    links = run("/usr/bin/otool", "-L", binary).stdout.decode().splitlines()[1:]
    require(links and all(line.strip().startswith(("/System/Library/", "/usr/lib/")) for line in links),
            "non-system dynamic dependency")
    return arch, info["CFBundleShortVersionString"], info["CFBundleVersion"]


def self_test(work, raw):
    """Negative controls operate exclusively on throwaway in-memory or extracted copies."""
    def rejects(reason, operation):
        try:
            operation()
        except Failure as error:
            require(str(error) == reason, f"negative control hit a different check: {error}")
        else:
            raise Failure(f"negative control passed unexpectedly: {reason}")

    def bad_zip(change):
        changed = io.BytesIO()
        with zipfile.ZipFile(io.BytesIO(raw)) as original, zipfile.ZipFile(changed, "w") as out:
            for item in original.infolist():
                data = original.read(item)
                if change == "symlink" and item.filename == ICON:
                    item.external_attr = (stat.S_IFLNK | 0o700) << 16
                if change == "owner" and item.filename == BINARY:
                    item.external_attr = (stat.S_IFREG | 0o655) << 16
                if change == "directory" and item.filename == CONTENTS:
                    item.external_attr = (stat.S_IFDIR | 0o111) << 16
                if change == "metadata" and item.filename == INFO:
                    item.extra += b"\xfe\xca\x09\x00/tmp/test"
                if change == "private" and item.filename == BINARY:
                    data += "/Users/fixture/src".encode("utf-16le")
                if change == "secret" and item.filename == NOTICES:
                    data += b"api_key=" + b"x" * 32
                # Keep the injected private values compressed, so they exercise
                # the per-file screen independently of the raw ZIP metadata check.
                item.compress_type = (zipfile.ZIP_DEFLATED if change in ("private", "secret")
                                      else zipfile.ZIP_STORED)
                out.writestr(item, data)
            if change == "traversal":
                out.writestr("../unexpected", b"test")
        extract(changed.getvalue(), work / "bad-zip")

    rejects("unexpected ZIP layout", lambda: bad_zip("traversal"))
    rejects("unsafe ZIP member type or permissions", lambda: bad_zip("symlink"))
    rejects("invalid owner or executable permissions", lambda: bad_zip("owner"))
    rejects("invalid owner or executable permissions", lambda: bad_zip("directory"))
    rejects("private build path detected", lambda: bad_zip("metadata"))
    rejects("private build path detected", lambda: bad_zip("private"))
    rejects("possible credential detected", lambda: bad_zip("secret"))
    # Even a valid new local signature must not broaden or omit a grant.
    entitlements = work / "reduced.plist"
    entitlements.write_bytes(plistlib.dumps({"com.apple.security.app-sandbox": True}))
    run("/usr/bin/codesign", "--force", "--sign", "-", "--options", "runtime",
        "--timestamp=none", "--entitlements", entitlements, work / APP)
    rejects("unexpected entitlements", lambda: verify_signature(work))
    with (work / NOTICES).open("ab") as payload:
        payload.write(b"tampered")
    rejects("codesign --verify failed", lambda: verify_signature(work))
    print("Passed 9 negative controls on disposable copies.")


def main():
    parser = argparse.ArgumentParser(prog="Scripts/release-check.sh",
                                     description="Verify Tidekeep locally without launching it.")
    parser.add_argument("archive", nargs="?", type=Path, help="ZIP to verify (default: dist/Tidekeep.zip)")
    parser.add_argument("--clean", action="store_true", help="build and check a fresh export of HEAD")
    parser.add_argument("--self-test", action="store_true", help="run rejection tests on disposable copies")
    args = parser.parse_args(sys.argv[2:])
    if args.clean and args.archive:
        parser.error("--clean builds its own archive")
    temp_root = run("/usr/bin/getconf", "DARWIN_USER_TEMP_DIR").stdout.decode().strip()
    with tempfile.TemporaryDirectory(prefix="tidekeep-release-", dir=temp_root) as temporary:
        work = Path(temporary).resolve()
        source = clean_build(work) if args.clean else REPO
        archive = args.archive or source / "dist/Tidekeep.zip"
        require(archive.is_file(), "no archive found. Run make app or use --clean")
        with archive.open("rb") as stream:
            raw = stream.read(MAX_BYTES + 1)
        extract(raw, work)
        verify_signature(work)
        arch, version, build = verify_contents(work, source)
        print(f"Verified Tidekeep {version} ({build}), {arch}, macOS 15.0+, ad-hoc sandbox signature.")
        print(f"ZIP SHA-256 {hashlib.sha256(raw).hexdigest()}")
        if args.self_test:
            self_test(work, raw)


try:
    main()
except Failure as error:
    sys.exit(f"Release check failed: {error}")
except (OSError, ValueError, KeyError, ExpatError, zipfile.BadZipFile,
        NotImplementedError, plistlib.InvalidFileException) as error:
    sys.exit(f"Release check failed while reading the package ({type(error).__name__}).")
PY
