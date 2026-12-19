#!/bin/sh
# Run only on a trusted, isolated Linux builder with a prebuilt Rattle checkout.
# This entry point never reports a skipped toolchain as successful verification.
set -eu
revision=3237c1496bb7566637d2bacf51c67d8c984d4e56

die() { printf '%s\n' "$*" >&2; exit 2; }
[ "$#" -eq 1 ] || die "Usage: $0 /path/to/anthropics-rattle-checkout"
[ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] || die 'Requires x86-64 Linux.'
grep -qw avx2 /proc/cpuinfo || die 'Requires AVX2.'
upstream=$(cd "$1" && pwd -P)
[ "$(git -C "$upstream" rev-parse HEAD)" = "$revision" ] || die "Expected revision $revision."
git -C "$upstream" diff --quiet HEAD -- || die 'Use a clean upstream checkout.'
[ -x "$upstream/rattle/build/rattle" ] || die 'Bootstrap the pinned Rattle compiler first.'
command -v bazel >/dev/null || die 'Requires Bazelisk as bazel.'
command -v rustc >/dev/null || die 'Requires rustc for the independent oracle.'

cd "$(dirname "$0")"
work=$(mktemp -d)
# Use absolute names even when a caller supplied a relative TMPDIR.
work=$(cd "$work" && pwd -P)
trap 'rm -rf "$work"' EXIT
mkdir "$work/lab"
ln -s "$upstream" "$work/upstream"
cp .bazelversion BUILD.bazel MODULE.bazel oracle.rs vectors.rs policy.rs "$work/lab/"
cp -R review proofs "$work/lab/"
cd "$work/lab"
printf 'Rattle revision %s\n' "$revision"
rustc --version
rustc --edition=2021 -D warnings oracle.rs -o "$work/oracle"
"$work/oracle" --emit > "$work/expected"

# Ignore external RC files. Build the library with proofs and request the
# executable verdict. Avoid stale output by working in a fresh workspace.
bazel --batch --ignore_all_rc_files build --sandbox_default_allow_network=false \
    --incompatible_strict_action_env //review:review //:vectors
./bazel-bin/vectors > "$work/actual"
cmp "$work/expected" "$work/actual"
echo 'Rattle build completed. All 65,536 executable outputs match the Rust oracle.'
