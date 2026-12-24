#!/bin/sh
# Leave the outer interval intact and omit one inner check at a time.
set -eu
cd "$(dirname "$0")/../implementations/cobol"
dir=$(mktemp -d build/decimal.XXXXXXXX)
trap 'rm -r "$dir"' EXIT
for kind in low high; do
    sed "/^rec-dependent-choice\./,/^rec-replay-product\./s/move rec-inner-$kind to/move rec-$kind to/" recordings.cpy > "$dir/$kind.cpy"
    sed "s@copy \"recordings.cpy\"\.@copy \"$dir/$kind.cpy\".@" worker.cob > "$dir/$kind.cob"
    "${COBC:-cobc}" -free -x -o "$dir/$kind" "$dir/$kind.cob" -lz
done
(
    cd ../../properties
    path="../implementations/cobol/$dir"
    python dependent_decimal.py --worker low "$path/low" --worker high "$path/high" --out "$path/observed.json"
    if [ "$#" = 1 ]; then
        cp "$path/observed.json" "$1"
    else
        python - "$path/observed.json" <<'PY'
import json
from pathlib import Path
import sys
actual = json.loads(Path(sys.argv[1]).read_text())
expected = json.loads(Path('reports/dependent-decimal-control.json').read_text())
for data in (actual,expected):
    del data['revision']
if actual != expected:
    raise SystemExit('Changed decimal interval controls')
PY
    fi
)
