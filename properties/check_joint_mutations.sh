#!/bin/sh
# Keep the production module files untouched, including during parallel builds.
set -eu
cd "$(dirname "$0")/../implementations/fortran"
dir=$(mktemp -d build/joint.XXXXXXXX)
trap 'rm -r "$dir"' EXIT
# Keep the historical omissions confined to failure windows. The new
# shared-path mutations also cover generation without a predicate.
for name in parity divisor adoption all_parity all_divisor; do
    case "$name" in
        parity) change='s/if(self%even.and.btest/if(len(self%lower)==0.and.self%even.and.btest/' ;;
        divisor) change='s/if(.not.divisible(y,self%modulus))/if(len(self%lower)==0.and..not.divisible(y,self%modulus))/' ;;
        all_parity) change='s/self%even.and./.false..and./' ;;
        all_divisor) change='s/if(.not.divisible(y,self%modulus))return/if(.false.)return/' ;;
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
    python projected_release.py --worker parity "$path/all_parity" --worker divisor "$path/all_divisor" \
        --out "$path/release.json"
    if [ "$#" = 2 ]; then
        cp "$path/release.json" "$2"
    fi
    if [ "$#" -ge 1 ]; then
        cp "$path/observed.json" "$1"
    else
        python - "$path/observed.json" "$path/release.json" <<'PY'
import json
from pathlib import Path
import sys

for filename, law in zip(sys.argv[1:], ['joint-filter', 'projected-release'], strict=True):
    actual = json.loads(Path(filename).read_text())
    expected = json.loads(Path(f'reports/{law}-control.json').read_text())
    for data in (actual, expected):
        del data['revision']
    if actual != expected:
        raise SystemExit(f'{law} mutation drift')
PY
    fi
)
