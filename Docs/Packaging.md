# Packaging Tidekeep on macOS

Tidekeep builds a single-architecture app for the current Mac. The local preview uses an ad-hoc signature, App Sandbox and the hardened runtime. It has no Developer ID signature or notarization.

Use macOS 15 or later with a full Xcode installation, Swift 6, Python 3 and a stable Rust toolchain with Cargo, Clippy and rustfmt. For offline builds, install the toolchains and cache the exact crates in [Cargo.lock](../Engine/Cargo.lock) first. A normal build populates the Cargo cache.

## Check a local archive

From the repository root, run these commands to test and package the working tree.

```sh
make check
make app
Scripts/release-check.sh --self-test
```

[The checker](../Scripts/release-check.sh) reads `dist/Tidekeep.zip` by default. To check an existing ZIP on its own, run `Scripts/release-check.sh` or pass the path to the archive as its final argument. The check uses the current checkout’s metadata, icon and locked dependency notices. Rebuild the ZIP after changing those files. The checker never launches the app, opens a project in Finder or changes the original ZIP.

The signed app lives in a checkout-specific local Swift build directory. `dist/Tidekeep.app` is a convenience link to that directory. Keep the ZIP if you need a self-contained copy. For a custom build directory, point `TIDEKEEP_SCRATCH` at a local folder outside any cloud sync provider.

## Verify committed source

```sh
Scripts/release-check.sh --clean --self-test
```

This captures the current commit with `git archive`, then runs `make check` and `make app` in a fresh, private temporary checkout with Cargo in offline mode. The Rust target directory stays in that checkout. Swift build products use a separate temporary directory. This excludes all local edits and existing build products. The checker validates the new ZIP against the exported resources and removes the temporary checkout and archive on exit. The original checkout’s `dist` remains untouched.

The output includes the SHA-256 digest of the exact ZIP under test. Archive timestamps, compiler versions and signing data can change between builds. The digest identifies one artifact. A matching set of checks across machines does not guarantee byte-for-byte identical output.

## What the checker verifies

- The ZIP contains exactly one app, its expected directories, one executable, its metadata, the icon, dependency notices and the code-signing resource envelope. Unexpected files, duplicates, links, unsafe permissions and oversized archives fail before extraction.
- The extracted copy passes strict code-signature verification. Both identifiers are `com.mertkanibir.tidekeep`. The signed entitlements allow only App Sandbox and read/write access to user-selected files.
- The metadata and Mach-O deployment target agree on macOS 15.0. The executable is a single arm64 or x86_64 slice with system dynamic dependencies.
- The signed metadata and icon match [Resources](../Resources). The coast is drawn by the executable. The walkthrough video and gallery images stay outside the app. The icon decodes into standard and Retina sizes from 16 to 512 points. The packaged dependency notices match a fresh offline report.
- The ZIP metadata and every unpacked file, including the executable, are checked for personal build paths and common credential patterns without printing matches. This is a heuristic check. Review new resources before sharing a build.

The optional `--self-test` exercises rejection of a traversal entry, a symbolic link, invalid file and directory permissions, private paths in ZIP metadata and the executable, a credential marker, an altered entitlement set and a modified signed resource. All mutations are confined to synthetic data or a disposable copy. A source build and a valid local signature alone cannot establish publisher identity or prove that an arbitrary ZIP came from a particular commit.

## Dependency notices

[LicenseReport.py](../Scripts/LicenseReport.py) reads locked Cargo metadata offline for the host target. It follows normal and build dependencies, identifies procedural macros as build tools and excludes development-only dependencies. It copies each cached crate’s MIT license text where permitted and includes the additional Unicode license for `unicode-ident`. An unreviewed source or license expression, or a missing license file, stops packaging.

The build writes `Contents/Resources/ThirdPartyNotices.txt` before signing. Run `Scripts/LicenseReport.py` to inspect the same report separately. Its scope is the engine’s Cargo dependencies. Toolchain components, operating system libraries and Tidekeep’s own licensing are outside the report.

Release packaging remaps Rust source paths, strips debug symbols from the staged executable before signing and excludes Finder sidecars from the ZIP. The original Swift build product and its debug symbols remain available locally.

## Optional Finder disk image

The disk image offers the signed app and an Applications shortcut, with standard and Retina versions of the illustrated coast. Building the image is optional. Neither the image nor the ZIP installs anything automatically. The app is still an ad-hoc signed preview.

The optional packager was tested on macOS 27 with Python 3.15. The pinned tooling requires Python 3.11 or later and a Mac with the `diskutil image` subcommands. These packaging tools are separate from the app's deployment requirements.

From the repository root, create an isolated environment in the ignored build folder.

```sh
python3 -m venv .build/dmg-env
.build/dmg-env/bin/python -m pip install -r Scripts/disk-image.requirements.txt
.build/dmg-env/bin/python Scripts/disk-image.py
```

The command rebuilds the ZIP, checks its contents, renders the original SwiftUI artwork offscreen, and creates a compressed image. It mounts its own image read-only at a private verification point, compares every file inside the app to the ZIP byte for byte, verifies the signature, checks the Applications link and Finder layout, then detaches it. The final file is `dist/Tidekeep.dmg`. No existing Applications folder is modified.

For another check without rebuilding, run `.build/dmg-env/bin/python Scripts/disk-image.py --verify-only` against the matching ZIP and image. The check reports the digest of each local artifact. Rebuilding can change timestamps and digests.
