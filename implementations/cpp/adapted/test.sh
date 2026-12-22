#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p build
flags='-std=c++20 -Wall -Wextra -Werror -ffp-contract=off -Iadapted/include'
"${CXX:-g++}" $flags adapted/test.cpp -lz -lgmpxx -lgmp -o build/adapted
build/adapted
json_dir=${JSON_DIR:-build}
if [ ! -f "$json_dir/json.hpp" ]; then
    curl -fsSL https://raw.githubusercontent.com/nlohmann/json/v3.12.0/single_include/nlohmann/json.hpp -o "$json_dir/json.hpp"
fi
echo "aaf127c04cb31c406e5b04a63f1ae89369fccde6d8fa7cdda1ed4f32dfc5de63  $json_dir/json.hpp" | sha256sum -c -
"${CXX:-g++}" $flags -I"$json_dir" adapted/worker.cpp -lz -lgmpxx -lgmp -o build/adapted-worker
replay='{"op":"replay","program":{"kind":"integer","lo":-100,"hi":100,"fail_at":10},"blob":"AAEAAAAACgEAAAAK"}'
printf '%s\n' "$replay" | build/adapted-worker | grep -Fq '"draws":[10],"phase":"final","verdict":"fail"'
printf '%s\n' '{"program":{"kind":"unknown"}}' | build/adapted-worker | grep -Fxq '{"error":"unsupported program"}'

# F129. The final tuple after exhausting duplicate proposals must be all ones.
bit='{"kind":"integer","lo":0,"hi":1}'
printf '{"program":{"kind":"tuple","parts":[%s,%s,%s]},"seed":0,"budget":11}\n' "$bit" "$bit" "$bit" |
    build/adapted-worker | grep -Fq '"draws":[[1,1,1]],"phase":"generate","verdict":"pass"}]}'
