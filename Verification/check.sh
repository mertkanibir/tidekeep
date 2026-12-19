#!/bin/sh
# Host-only differential test. No network, Rattle install or project access.
set -eu
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

rustc --edition=2021 -D warnings oracle.rs -o "$work/oracle"
"$work/oracle" --emit > "$work/expected"

# The model is intentionally in a small Rust-compatible subset. Project only
# its body for a host test. The real contracts are checked separately on Linux.
sed -e '/^#\[total\]$/d' -e '/^    ensures { .* }$/d' review/src/lib.rt > "$work/review.rs"
rustc --edition=2021 -D warnings --crate-type=lib "$work/review.rs" -o "$work/libreview.rlib"
rustc --edition=2021 -D warnings --extern review="$work/libreview.rlib" vectors.rs -o "$work/vectors"
"$work/vectors" > "$work/actual"
cmp "$work/expected" "$work/actual"
echo 'All words match the host projection of the model. No AnTT proofs ran.'
