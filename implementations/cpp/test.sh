#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p build
flags='-std=c++20 -Wall -Wextra -Werror -ffp-contract=off -Iinclude'
"${CXX:-g++}" $flags test.cpp -lz -lgmpxx -lgmp -o build/test
build/test
json_dir=${JSON_DIR:-build}
if [ ! -f "$json_dir/json.hpp" ]; then
    curl -fsSL https://raw.githubusercontent.com/nlohmann/json/v3.12.0/single_include/nlohmann/json.hpp -o "$json_dir/json.hpp"
fi
echo "aaf127c04cb31c406e5b04a63f1ae89369fccde6d8fa7cdda1ed4f32dfc5de63  $json_dir/json.hpp" | sha256sum -c -
"${CXX:-g++}" $flags -I"$json_dir" check.cpp -lz -lgmpxx -lgmp -o build/check
build/check ../../fixtures

# Reject both skipped kinds and incorrect traces without needing Python.
negative=$(mktemp -d)
trap 'rm -f "$negative/case.json" "$negative/error"; rmdir "$negative"' EXIT
for kind in unknown boolean; do
    printf '{"settings":{"test_cases":1},"runs":[{"seed":0,"program":{"kind":"%s"},"trace":[],"result":{"status":"pass"}}]}\n' "$kind" > "$negative/case.json"
    if build/check "$negative" 2>"$negative/error"; then
        echo "verifier accepted invalid $kind fixture" >&2
        exit 1
    fi
    case $kind in
        unknown) grep -q 'unsupported program' "$negative/error" ;;
        boolean) grep -q 'mismatch' "$negative/error" ;;
    esac
done

# F78. The worker must encode the final two choices without list flags.
pair='{"seed":4662251092761699030,"budget":1,"program":{"kind":"list","minimum":2,"maximum":2,"lo":0,"hi":1,"fail_at":1}}'
printf '%s\n' "$pair" | build/check | grep -Fq '"blob":"AXicY2IAAi5GBjjFCAABBgAa"'

sh test_list_replay.sh build/check
sh test_tree_replay.sh build/check
sh test_address_replay.sh build/check
sh test_float_open.sh build/check
sh test_affine_width.sh build/check
sh test_dependent_replay.sh build/check
