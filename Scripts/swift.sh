#!/bin/bash
# SwiftPM doesn't watch the external Rust archive. Tie incremental builds to its contents.
set -euo pipefail
cd "$(dirname "$0")/.."
# Xcode supplies the SwiftUI macro plug-ins. Never change the user's system selection.
if [[ -z ${DEVELOPER_DIR:-} && "$(xcode-select -p)" == *CommandLineTools* ]]; then
    for xcode in /Applications/Xcode.app /Applications/Xcode-beta.app; do
        if [[ -d $xcode ]]; then export DEVELOPER_DIR="$xcode/Contents/Developer"; break; fi
    done
fi
cmd=$1
shift
fingerprint=$(shasum -a 256 Engine/target/release/libtide_engine.a | cut -c1-16)
# Signing test bundles inside a synced checkout can fail as soon as the
# provider attaches Finder metadata. Keep Swift build products on local disk.
checkout=$(printf '%s' "$PWD" | shasum -a 256 | cut -c1-16)
scratch="${TIDEKEEP_SCRATCH:-$HOME/Library/Caches/com.mertkanibir.tidekeep/build/$checkout}"
exec swift "$cmd" --scratch-path "$scratch" -Xswiftc "-DTIDE_ENGINE_$fingerprint" "$@"
