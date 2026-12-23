#!/bin/sh
# Supplementary executable-only build. No Rattle contracts are checked.
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp src/stream.rs "$tmp/"
sed -e '/^#\[total\]$/d' -e '/^    requires {/d' -e '/^    ensures {/d' src/lib.rt > "$tmp/lib.rs"
rustc --edition 2021 --crate-name aufheben --crate-type lib "$tmp/lib.rs" -o "$tmp/libaufheben.rlib"
rustc --edition 2021 --extern aufheben="$tmp/libaufheben.rlib" --test worker/src/main.rs -o "$tmp/tests"
"$tmp/tests" >&2
rustc --edition 2021 --extern aufheben="$tmp/libaufheben.rlib" worker/src/main.rs -o "$tmp/worker"
if [ "${1:-}" = --fixtures ]; then
    ./verify.sh "$tmp/worker"
else
    "$tmp/worker" "$@"
fi
