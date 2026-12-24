#!/bin/sh
# Retain only the low word in Lua, or ignore a divisor wider than C wide.
set -eu
cd "$(dirname "$0")"
dir=$(mktemp -d)
trap 'rm -r "$dir"' EXIT
law=list_total
path=$1
case "$1" in
    c|order)
        edit='s/p.zero_sum_only = true;/p.zero_sum_only = false;/'
        if [ "$1" = order ]; then
            law=list_order
            path=c
            # Read signed elements in reverse order. The verdict stays identical.
            edit='s/p->values\[i\] = xs\[i\]/p->values[i] = xs[p->size-1-i]/'
        fi
        sed "$edit" ../implementations/c/worker.c > "$dir/worker.c"
        "${CC:-cc}" -I../implementations/c ${CPPFLAGS:-} -O1 -std=c11 -ffp-contract=off -DAH_EXTENDED \
            "$dir/worker.c" ../implementations/c/hegel.c ${JSON_LIB:--ljson-c} -lm -lz -o "$dir/worker"
        worker="$dir/worker" ;;
    lua)
        cp ../implementations/lua/*.lua "$dir/"
        sed -i '/if carry ~= 0 then sum = projection.map/d' "$dir/protocol.lua"
        worker="${LUA:-lua} $dir/worker.lua" ;;
    *) exit 2 ;;
esac
python "$law.py" --worker "$path" "$worker" --out "$dir/actual.json"
report="reports/$(echo "$law" | tr _ -)-control-$path.json"
if [ "${2:-}" = --record ]; then
    cp "$dir/actual.json" "$report"
else
    python - "$dir/actual.json" "$report" <<'PY'
import json
from pathlib import Path
import sys
actual, expected = (json.loads(Path(p).read_text()) for p in sys.argv[1:])
for data in (actual,expected):
    del data['revision']
if actual != expected:
    raise SystemExit('Changed list sum mutation')
PY
fi
