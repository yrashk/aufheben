#!/bin/sh
# Keep the production module files untouched, including during parallel builds.
set -eu
cd "$(dirname "$0")/../implementations/fortran"
dir=$(mktemp -d build/joint.XXXXXXXX)
trap 'rm -r "$dir"' EXIT
for name in parity divisor adoption; do
    case "$name" in
        parity) change='s/self%even.and./.false..and./' ;;
        divisor) change='s/mod(y,self%divisor)\/=0/.false./' ;;
        adoption) change='s/if(fresh)seen(j)%accepted=.*/if(fresh)seen(j)%accepted=.false./' ;;
    esac
    sed "$change" scalar.f90 >"$dir/$name.f90"
    "${FC:-gfortran}" -std=f2018 -fwrapv -ffp-contract=off -J"$dir" -Ibuild \
        "$dir/$name.f90" worker.f90 build/products.o build/aufheben.o build/recordings.o build/short_deflate.o \
        -lz -o "$dir/$name"
done
(
    cd ../../properties
    path="../implementations/fortran/$dir"
    python joint_filter.py --worker parity "$path/parity" --worker divisor "$path/divisor" \
        --worker adoption "$path/adoption" --out "$path/observed.json"
    if [ "$#" = 1 ]; then
        cp "$path/observed.json" "$1"
    else
        python - "$path/observed.json" <<'PY'
import json
from pathlib import Path
import sys

actual = json.loads(Path(sys.argv[1]).read_text())
expected = json.loads(Path('reports/joint-filter-control.json').read_text())
for data in (actual, expected):
    del data['revision']
if actual != expected:
    raise SystemExit('joint-filter mutation drift')
PY
    fi
)
