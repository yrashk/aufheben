#!/bin/sh
# Check which choice determines the verdict and which bytes survive replay.
set -eu
cd "$(dirname "$0")/../implementations/fortran"
dir=$(mktemp -d build/triple.XXXXXXXX)
trap 'rm -r "$dir"' EXIT
sed '/function dependent_event/,/end function/s/window%classify(z)/window%classify(x)/' worker.f90 >"$dir/endpoint.f90"
sed '/function dependent_event/,/end function/s/\/\/canonical\/\//\/\/blob\/\//' worker.f90 >"$dir/suffix.f90"
for name in endpoint suffix; do
    ${FC:-gfortran} -std=f2018 -fwrapv -ffp-contract=off -J"$dir" -Ibuild \
        "$dir/$name.f90" build/products.o build/aufheben.o build/scalar.o build/recordings.o build/short_deflate.o -lz -o "$dir/$name"
done
(
    cd ../../properties
    path="../implementations/fortran/$dir"
    python dependent_failure.py --worker endpoint "$path/endpoint" --worker suffix "$path/suffix" --out "$path/observed.json"
    if [ "$#" = 1 ]; then
        cp "$path/observed.json" "$1"
    else
        python - "$path/observed.json" <<'PY'
import json
from pathlib import Path
import sys

actual = json.loads(Path(sys.argv[1]).read_text())
expected = json.loads(Path('reports/dependent-failure-control.json').read_text())
for data in (actual, expected):
    del data['revision']
if actual != expected:
    raise SystemExit('Changed dependent replay controls')
PY
    fi
)
