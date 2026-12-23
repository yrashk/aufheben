#!/bin/sh
# Cross-check executable statements under rustc. This skips the AnTT obligations.
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
./compat-lib.sh "$tmp"
cat tests.rs >> "$tmp/lib.rs"
rustc --edition 2021 --test "$tmp/lib.rs" -o "$tmp/tests"
"$tmp/tests"
rustc --edition 2021 "$tmp/lib.rs" -o "$tmp/check"
python3 check.py "$tmp/check" "$@"
