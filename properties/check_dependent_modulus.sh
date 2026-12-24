#!/bin/sh
# Break a different arithmetic decision in each implementation.
set -eu
cd "$(dirname "$0")"
dir=$(mktemp -d)
trap 'rm -r "$dir"' EXIT
case "$1" in
    c)
        # Ignore divisors that did not fit the compiled signed type.
        cp ../implementations/c/worker.c "$dir/"
        sed 's/p->map && !large_multiple/false \&\& !large_multiple/' ../implementations/c/dependent.inc >"$dir/dependent.inc"
        "${CC:-cc}" -I../implementations/c ${CPPFLAGS:-} -O1 -std=c11 -ffp-contract=off -DAH_EXTENDED \
            "$dir/worker.c" ../implementations/c/hegel.c ${JSON_LIB:--ljson-c} -lm -lz -o "$dir/worker"
        worker="$dir/worker"; seed=1523101 ;;
    lua)
        cp ../implementations/lua/*.lua "$dir/"
        sed -i 's/if r == "0" then return true/if r == "0" then return false/' "$dir/projection.lua"
        worker="${LUA:-lua} $dir/worker.lua"; seed=0 ;;
    cobol)
        # Leave an exact multiple unreduced.
        (cd ../implementations/cobol
         sed 's/) < modulus-digits/) <= modulus-digits/' worker.cob >"$dir/worker.cob"
         "${COBC:-cobc}" -free -x -o "$dir/worker" "$dir/worker.cob" -lz)
        worker="$dir/worker"; seed=1523101 ;;
    *) exit 2 ;;
esac
python dependent_modulus.py --seed "$seed" --worker "$1" "$worker" --out "$dir/actual.json"
report="reports/dependent-modulus-control-$1.json"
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
    raise SystemExit('Changed large divisor control')
PY
fi
