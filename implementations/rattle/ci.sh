#!/usr/bin/env bash
# Reuse only the compiler. Recheck the port and its library dependencies.
set -euo pipefail
cd "$(dirname "$0")"
test "$(uname -sm)" = 'Linux x86_64'
grep -qw avx2 /proc/cpuinfo
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
revision=3237c1496bb7566637d2bacf51c67d8c984d4e56
asset=rattle-3237c149-linux-x86_64
fetch() {
    curl -fsSL --retry 3 "$1" -o "$2"
    echo "$3  $2" | sha256sum -c -
}
fetch https://github.com/bazelbuild/bazelisk/releases/download/v1.27.0/bazelisk-linux-amd64 \
    "$scratch/bazel" e1508323f347ad1465a887bc5d2bfb91cffc232d11e8e997b623227c6b32fb76
chmod +x "$scratch/bazel"
export PATH="$scratch:$PATH"
git init -q "$scratch/src"
git -C "$scratch/src" fetch -q --depth=1 https://github.com/anthropics/rattle "$revision"
git -C "$scratch/src" checkout -q --detach FETCH_HEAD
test "$(git -C "$scratch/src" rev-parse HEAD)" = "$revision"
rattle="$scratch/src/rattle"
fetch "https://github.com/yrashk/aufheben/releases/download/$asset/$asset.tar.gz" \
    "$scratch/archive" 41d89ded024a210e10628f5bffd714a1dc410095e3bb8c7607e006fbd2c64e8d
tar -C "$rattle" -xzf "$scratch/archive" build/rattle
echo "f33002fbf311d44a0c1d4df229dbcbed5bdb06e401a992fb12f615fdc35747e0  $rattle/build/rattle" | sha256sum -c -
flags=(--define=checked=off --override_module="rattle=$rattle" --jobs=3)
bazel test "${flags[@]}" --test_output=errors //:aufheben_test //worker:worker_test
bazel build "${flags[@]}" //:aufheben //worker:worker
./verify.sh ./bazel-bin/worker/worker | tee "$scratch/check"
awk '{split($2,m,"="); split($4,r,"="); split($3,s,"="); skipped+=s[2]; matched+=m[2]; replayed+=r[2]}
     END {exit !(matched >= 739 && replayed >= 198 && skipped == 0)}' "$scratch/check"
