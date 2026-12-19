#!/bin/bash
# Opt-in measurement only. No user-selected path, no app launch, no persistent build products.
set -euo pipefail
umask 077
minimum=1
if [[ $# == 1 && $1 == --million ]]; then
    minimum=8
elif (( $# != 0 )); then
    echo 'Usage: Scripts/benchmark.sh [--million]. Folder paths are not accepted.' >&2
    exit 2
fi
cd "$(dirname "$0")/.."
base=$(cd "$(/usr/bin/getconf DARWIN_USER_TEMP_DIR)" && pwd -P)
available=$(/bin/df -Pk "$base" | /usr/bin/awk 'END { print $4 }')
if [[ ! $available =~ ^[0-9]+$ ]] || (( available < minimum * 1048576 )); then
    echo "The temporary volume needs at least $minimum GiB of available space." >&2
    exit 1
fi
work=$(/usr/bin/mktemp -d "$base/tidekeep-benchmark.XXXXXXXX")
identity=$(/usr/bin/stat -f '%d:%i' "$work")
cleanup() {
    if [[ $work == "$base"/tidekeep-benchmark.???????? && -d $work && ! -L $work && -O $work ]] &&
        [[ $(/usr/bin/stat -f '%d:%i' "$work") == "$identity" ]]; then
        /bin/rm -rf -- "$work"
    else
        echo 'The temporary folder changed. Cleanup skipped.' >&2
        return 1
    fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

export PATH="$HOME/.cargo/bin:$PATH"
export CARGO_TARGET_DIR="$work/rust" CARGO_NET_OFFLINE=true CARGO_BUILD_JOBS=2
Scripts/engine.sh
/usr/bin/swiftc -O -j 2 -whole-module-optimization -swift-version 6 -parse-as-library \
    -target "$(/usr/bin/uname -m)-apple-macosx15.0" \
    -module-cache-path "$work/modules" -I Sources/CTideEngine -L "$CARGO_TARGET_DIR/release" -ltide_engine \
    Sources/TideCore/ScanReport.swift Sources/TideCore/Scanner.swift Scripts/Benchmark.swift \
    -o "$work/benchmark"
cd "$work"
TMPDIR="$base/" ./benchmark "$@"
