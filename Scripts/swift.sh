#!/bin/bash
# SwiftPM doesn't watch the external Rust archive. Tie incremental builds to its contents.
set -euo pipefail
cd "$(dirname "$0")/.."
cmd=$1
shift
fingerprint=$(shasum -a 256 Engine/target/release/libtide_engine.a | cut -c1-16)
exec swift "$cmd" -Xswiftc "-DTIDE_ENGINE_$fingerprint" "$@"
