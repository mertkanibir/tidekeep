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
exec swift "$cmd" -Xswiftc "-DTIDE_ENGINE_$fingerprint" "$@"
