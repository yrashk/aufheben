#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p build
flags='-std=c++20 -Wall -Wextra -Werror -ffp-contract=off -Iinclude'
"${CXX:-g++}" $flags test.cpp -lz -o build/test
build/test
json_dir=${JSON_DIR:-build}
if [ ! -f "$json_dir/json.hpp" ]; then
    curl -fsSL https://raw.githubusercontent.com/nlohmann/json/v3.12.0/single_include/nlohmann/json.hpp -o "$json_dir/json.hpp"
fi
echo "aaf127c04cb31c406e5b04a63f1ae89369fccde6d8fa7cdda1ed4f32dfc5de63  $json_dir/json.hpp" | sha256sum -c -
"${CXX:-g++}" $flags -I"$json_dir" check.cpp -lz -o build/check
build/check ../../fixtures
