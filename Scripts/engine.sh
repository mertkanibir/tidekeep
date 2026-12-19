#!/bin/bash
# Suppress absolute source paths in the native library, including dependencies.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.cargo/bin:$PATH"
separator=$'\x1f'
flags=${CARGO_ENCODED_RUSTFLAGS:-}
if [[ -z "$flags" && -n "${RUSTFLAGS:-}" ]]; then
    flags="${RUSTFLAGS// /$separator}"
fi
append_flag() {
    if [[ -n "$flags" ]]; then flags+="$separator"; fi
    flags+="$1"
}
append_flag "--remap-path-prefix=$PWD=/tidekeep"
append_flag "--remap-path-prefix=${CARGO_HOME:-$HOME/.cargo}=/cargo"
append_flag "--remap-path-prefix=${RUSTUP_HOME:-$HOME/.rustup}=/rustup"
export CARGO_ENCODED_RUSTFLAGS="$flags"
exec cargo build --release --locked --manifest-path Engine/Cargo.toml
