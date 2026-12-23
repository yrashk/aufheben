#!/bin/sh
# The worker emits one draw per callback. Keep all requests in one process
# to check that the seen cache and pending proposals reset at the next seed.
set -eu
build/worker <<'JSON' | awk -F'"draws":' '
NR == 1 {
    if (NF != 33 || index($12, "[[false,true,false,true,false]],") != 1 ||
        index($33, "[[false,true,false,false,true]],") != 1) exit 1
}
NR == 2 {
    if (NF != 33 || index($12, "[[[true,[false]],[false,[false]]]],") != 1 ||
        index($33, "[[[false,[false]],[true,[false]]]],") != 1) exit 1
}
NR == 3 {
    if (NF != 33 || index($12, "[[[false,false],[true,false]]],") != 1 ||
        index($33, "[[[true,false],[false,false]]],") != 1) exit 1
}
END { if (NR != 3) exit 1 }'
{"seed":1465061,"budget":32,"program":{"kind":"tuple","parts":[{"kind":"weighted","p":0.0},{"kind":"weighted","p":1.0},{"kind":"boolean"},{"kind":"boolean"},{"kind":"boolean"}]}}
{"seed":1465921,"budget":32,"program":{"kind":"tuple","parts":[{"kind":"tuple","parts":[{"kind":"boolean"},{"kind":"tuple","parts":[{"kind":"weighted","p":0.0}]}]},{"kind":"tuple","parts":[{"kind":"weighted","p":0.5},{"kind":"tuple","parts":[{"kind":"weighted","p":0.0}]}]}]}}
{"seed":1465921,"budget":32,"program":{"kind":"tuple","parts":[{"kind":"tuple","parts":[{"kind":"boolean"},{"kind":"weighted","p":0.0}]},{"kind":"tuple","parts":[{"kind":"weighted","p":0.5},{"kind":"weighted","p":0.0}]}]}}
JSON
