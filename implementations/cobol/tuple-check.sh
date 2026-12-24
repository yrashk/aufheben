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

# Copying a block first checks only the leading choice's constraints.
# A copied 35 is outside both destination intervals. Reversing the
# fields instead prevents a whole-block copy across those intervals.
build/worker <<'JSON' | awk -F'"draws":' '
NR == 1 {
    if (NF != 12 || index($11, "[[[false,35],[true,67]]],") != 1 ||
        index($12, "[[[false,35],[false,66]]],") != 1) exit 1
}
NR == 2 {
    if (NF != 12 || index($12, "[[[false,[35,true]],[false,[-66,true]]]],") != 1) exit 1
}
NR == 3 {
    if (NF != 12 || index($12, "[[[34,false],[-65,false]]],") != 1) exit 1
}
END { if (NR != 3) exit 1 }'
{"program":{"kind":"tuple","parts":[{"kind":"tuple","parts":[{"kind":"boolean"},{"kind":"integer","lo":33,"hi":36}]},{"kind":"tuple","parts":[{"kind":"weighted","p":0.5},{"kind":"integer","lo":65,"hi":68}]}]},"seed":1467011,"budget":11}
{"program":{"kind":"tuple","parts":[{"kind":"tuple","parts":[{"kind":"boolean"},{"kind":"tuple","parts":[{"kind":"integer","lo":33,"hi":36},{"kind":"weighted","p":0.5}]}]},{"kind":"tuple","parts":[{"kind":"weighted","p":0.5},{"kind":"tuple","parts":[{"kind":"integer","lo":-68,"hi":-65},{"kind":"boolean"}]}]}]},"seed":1467011,"budget":11}
{"program":{"kind":"tuple","parts":[{"kind":"tuple","parts":[{"kind":"integer","lo":33,"hi":36},{"kind":"boolean"}]},{"kind":"tuple","parts":[{"kind":"integer","lo":-68,"hi":-65},{"kind":"weighted","p":0.5}]}]},"seed":1467011,"budget":11}
JSON

# A narrow interval can still straddle the CDF transition at 256.
build/worker <<'JSON' | grep -Fq '"draws":[[239,258,146,112,116]]'
{"program":{"kind":"tuple","parts":[{"kind":"integer","lo":6,"hi":261},{"kind":"integer","lo":6,"hi":261},{"kind":"integer","lo":6,"hi":261},{"kind":"integer","lo":6,"hi":261},{"kind":"integer","lo":6,"hi":261}]},"seed":4297396995192275050,"budget":2}
JSON

# Only raw choices participate in copy proposals, including zero-scale
# maps. Reuse the process to check scalar, nested and mixed layouts.
build/worker <<'JSON' | awk -F'"draws":' '
NR == 1 {
    if (NF != 12 || index($11, "[[9,4]],") != 1 ||
        index($12, "[[9,-2]],") != 1 || gsub(/"value":4,/, "", $12) != 2) exit 1
}
NR == 2 {
    if (NF != 13 || index($12, "[[4,5,false,1,7]],") != 1 ||
        index($13, "[[4,5,false,4,7]],") != 1 || gsub(/"value":3,/, "", $12) != 2) exit 1
}
NR == 3 {
    if (NF != 13 || index($13, "[[[-2,2],[9,2],[0,7]]],") != 1) exit 1
}
NR == 4 {
    if (NF != 2 || index($2, "[7],") != 1 || !index($2, "\"value\":-3,")) exit 1
}
NR == 5 {
    if (!index($1, "\"error\"")) exit 1
}
END { if (NR != 5) exit 1 }'
{"seed":42,"budget":11,"program":{"kind":"tuple","parts":[{"kind":"affine","lo":-5,"hi":5,"scale":2,"offset":1},{"kind":"affine","lo":-5,"hi":5,"scale":-3,"offset":10}]}}
{"seed":42,"budget":12,"program":{"kind":"tuple","parts":[{"kind":"integer","lo":-5,"hi":5},{"kind":"affine","lo":-5,"hi":5,"scale":2,"offset":1},{"kind":"boolean"},{"kind":"affine","lo":-5,"hi":5,"scale":-3,"offset":10},{"kind":"affine","lo":-5,"hi":5,"scale":0,"offset":7}]}}
{"seed":42,"budget":12,"program":{"kind":"tuple","parts":[{"kind":"tuple","parts":[{"kind":"affine","lo":-5,"hi":5,"scale":-3,"offset":10},{"kind":"integer","lo":-5,"hi":5}]},{"kind":"tuple","parts":[{"kind":"affine","lo":-5,"hi":5,"scale":2,"offset":1},{"kind":"integer","lo":-5,"hi":5}]},{"kind":"tuple","parts":[{"kind":"integer","lo":-5,"hi":5},{"kind":"affine","lo":-5,"hi":5,"scale":0,"offset":7}]}]}}
{"seed":42,"budget":1,"program":{"kind":"affine","lo":-5,"hi":5,"scale":-2,"offset":1}}
{"seed":42,"budget":1,"program":{"kind":"affine","lo":-5,"hi":5,"scale":1}}
JSON

# ACCEPT used to split a long line into multiple requests. A complete
# oversized line should also produce one response, then resume cleanly.
awk 'BEGIN {
    p = "{\"seed\":1,\"budget\":1,\"program\":{\"kind\":\"boolean\"}}"
    printf "%-9500s\n%-71000s\n%s\n", p, p, p
}' | build/worker | awk '
NR==1 {first=$0; if (!index($0,"\"trace\"")) exit 1}
NR==2 {if (!index($0,"\"error\"")) exit 1}
NR==3 {if ($0 != first) exit 1}
END {if (NR!=3) exit 1}'

# Replay the same mapped draw at an inclusive endpoint, then require
# one more item inside the second tuple. A shorter source loses the integer.
build/worker <<'JSON' | awk '
NR == 1 && /"verdict":"fail","draws":\[\[true,\[-11\]\]\]/ { ok++ }
NR == 2 && /"verdict":"pass","draws":\[\[true,\[-11\]\]\]/ { ok++ }
NR == 3 && /"error"/ { ok++ }
END { if (NR != 3 || ok != 3) exit 1 }'
{"op":"replay","program":{"fail_at":[true,[-11]],"parts":[{"kind":"weighted","p":1},{"kind":"tuple","parts":[{"kind":"affine","lo":1,"hi":9,"scale":-2,"offset":1}]}],"kind":"tuple"},"blob":"AAIAAAAACgEAAAAFAAoBAAAABg=="}
{"op":"replay","program":{"fail_at":[true,[-11,0]],"parts":[{"kind":"weighted","p":1},{"kind":"tuple","parts":[{"kind":"affine","lo":1,"hi":9,"scale":-2,"offset":1}]}],"kind":"tuple"},"blob":"AAIAAAAACgEAAAAFAAoBAAAABg=="}
{"op":"replay","program":{"parts":[{"kind":"weighted","p":1},{"kind":"integer","lo":1,"hi":9}],"kind":"tuple"},"blob":"AAEAAAAACgEAAAAF"}
JSON
