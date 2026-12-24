#!/bin/sh
# Keep the earlier coarse uniform shortcut and constant prefix step as controls.
set -eu
cd "$(dirname "$0")/../implementations/cobol"
mkdir -p build
dir=$(mktemp -d build/distant.XXXXXXXX)
trap 'rm -r "$dir"' EXIT
sed 's/if sh-keep = 8 or 16 or 32 compute sh-stride = sh-keep \/ 2/if sh-keep = 8 move 4 to sh-stride/' scalar.cpy > "$dir/stride.cpy"
sed "s@copy \"scalar.cpy\".@copy \"$dir/stride.cpy\".@" worker.cob > "$dir/stride.cob"
sed 's/ and ah-max - ah-min < 98304//' tail.cpy > "$dir/uniform.cpy"
sed "s@copy \"tail.cpy\".@copy \"$dir/uniform.cpy\".@" aufheben.cpy > "$dir/engine.cpy"
sed "s@copy \"aufheben.cpy\".@copy \"$dir/engine.cpy\".@" worker.cob > "$dir/uniform.cob"
for kind in stride uniform; do
    "${COBC:-cobc}" -free -x -o "$dir/$kind" "$dir/$kind.cob" -lz
done
(
    cd ../../properties
    path="../implementations/cobol/$dir"
    python cdf_distant.py --worker stride "$path/stride" --worker uniform "$path/uniform" --out "$path/observed.json"
    python - "$path/observed.json" <<'PY'
import json
from pathlib import Path
import sys

actual = json.loads(Path(sys.argv[1]).read_text())
expected = json.loads(Path('reports/cdf-distant-control.json').read_text())
for data in (actual, expected):
    del data['revision']
if actual != expected:
    raise SystemExit('Distant cutoff mutation evidence changed')
PY
)
