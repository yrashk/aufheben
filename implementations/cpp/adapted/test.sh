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

build/adapted-worker ../../fixtures
negative=$(mktemp -d)
trap 'rm -f "$negative/case.json" "$negative/error"; rmdir "$negative"' EXIT
printf '%s\n' '{"runs":[{"program":{"kind":"list","lo":0,"hi":1,"minimum":2,"maximum":2},"budget":1,"seed":0,"trace":[],"result":{"status":"pass"}}]}' >"$negative/case.json"
if build/adapted-worker "$negative" 2>"$negative/error"; then
    echo 'adapted verifier accepted a missing trace' >&2
    exit 1
fi
grep -q mismatch "$negative/error"

sh test_list_replay.sh build/adapted-worker
sh test_tree_replay.sh build/adapted-worker
sh test_address_replay.sh build/adapted-worker
sh test_float_open.sh build/adapted-worker

# F167. Both paths yield 0, but only the correct last callback has a retry.
tree='{"program":{"kind":"tree","depth":2,"leaves":1,"lo":0,"hi":0},"seed":["integer","15998078693349660343"],"budget":12}'
printf '%s\n' "$tree" | build/adapted-worker |
    grep -Eq '"p":0\.2\}[^]]*\],"draws":\[0\],"phase":"generate","verdict":"pass"\}\]\}$'

# F170. Two tagged integer leaves must not become a one-key JSON object.
leaf='["integer","-9223372036854775808"]'
printf '{"program":{"kind":"tree","depth":1,"leaves":2,"lo":%s,"hi":%s},"seed":1451980,"budget":8}\n' "$leaf" "$leaf" |
    build/adapted-worker | grep -Fq "\"draws\":[[$leaf,$leaf]]"
sh test_affine_width.sh build/adapted-worker
sh test_dependent_replay.sh build/adapted-worker
