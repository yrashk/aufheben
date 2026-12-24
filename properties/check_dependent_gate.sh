#!/bin/sh
# Disable each filter independently.
set -eu
cd "$(dirname "$0")/../implementations/fortran"
dir=$(mktemp -d build/triple.XXXXXXXX)
trap 'rm -r "$dir"' EXIT
sed "s/window%even=field(p,'even_only','false')=='true'/window%even=.false./" worker.f90 >"$dir/parity.f90"
sed "s/window%modulus=digits(field(p,'multiple_of','1'))/window%modulus='1'/" worker.f90 >"$dir/divisor.f90"
for name in parity divisor; do
    ${FC:-gfortran} -std=f2018 -fwrapv -ffp-contract=off -J"$dir" -Ibuild \
        "$dir/$name.f90" build/products.o build/aufheben.o build/scalar.o build/recordings.o build/short_deflate.o -lz -o "$dir/$name"
done
(
    cd ../../properties
    path="../implementations/fortran/$dir"
    python dependent_gate.py --worker parity "$path/parity" --worker divisor "$path/divisor" --out "$path/observed.json"
    if [ "$#" = 1 ]; then
        cp "$path/observed.json" "$1"
    else
        python - "$path/observed.json" <<'PY'
import json
from pathlib import Path
import sys

actual = json.loads(Path(sys.argv[1]).read_text())
expected = json.loads(Path('reports/dependent-gate-control.json').read_text())
for data in (actual, expected):
    del data['revision']
if actual != expected:
    raise SystemExit('Changed dependent replay controls')
PY
    fi
)
