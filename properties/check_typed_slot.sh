#!/bin/sh
# Two variants preserve numeric equality while corrupting different types.
set -eu
cd "$(dirname "$0")/../implementations/fortran"
dir=$(mktemp -d build/slot.XXXXXXXX)
trap 'rm -r "$dir"' EXIT
sed 's/text=boolean(x)/text=boolean(x); if(p==0.or.p==1)text=decimal(n)/' products.f90 >"$dir/numeric.f90"
sed '/! A forced Boolean never consults/a\
       if(k<=size(self%tape))then\
          if(.not.self%tape(k)%flag.and.self%tape(k)%value==lo)return\
       end if' aufheben.f90 >"$dir/record.f90"
for name in record numeric; do
    if [ "$name" = record ]; then
        sources="$dir/record.f90 build/products.o"
    else
        sources="build/aufheben.o $dir/numeric.f90"
    fi
    ${FC:-gfortran} -std=f2018 -fwrapv -ffp-contract=off -J"$dir" -Ibuild \
        $sources worker.f90 build/scalar.o build/recordings.o build/short_deflate.o -lz -o "$dir/$name"
done
(
    cd ../../properties
    path="../implementations/fortran/$dir"
    python typed_slot.py --worker numeric "$path/numeric" --worker record "$path/record" --out "$path/observed.json"
    if [ "$#" = 1 ]; then
        cp "$path/observed.json" "$1"
    else
        python - "$path/observed.json" <<'PY'
import json
from pathlib import Path
import sys

actual = json.loads(Path(sys.argv[1]).read_text())
expected = json.loads(Path('reports/typed-slot-control.json').read_text())
for data in (actual, expected):
    del data['revision']
if actual != expected:
    raise SystemExit('Changed typed replay controls')
PY
    fi
)
