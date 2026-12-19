#!/bin/sh
# Host-only differential test. No network, Rattle install or project access.
set -eu
cd "$(dirname "$0")"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
rustc --edition=2021 -D warnings oracle.rs -o "$work/oracle"
"$work/oracle"
