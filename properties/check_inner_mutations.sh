#!/bin/sh
# Ignore nested lengths, or report the original tape after replay.
set -eu
cd "$(dirname "$0")/../implementations/ada"
base=$PWD
dir=$(mktemp -d build/inner.XXXXXXXX)
trap 'rm -r "$dir"' EXIT
(
    cd "$dir"
    for name in prefix echo; do
        case "$name" in
            prefix) sed 's/return Left.Last_Index - Right.Last_Index;/return 0;/' "$base/worker.adb" ;;
            echo) sed 's/\& Result.Blob \&/\& Blob \&/' "$base/worker.adb" ;;
        esac > worker.adb
        gnatmake -q -gnat2022 -gnata -I"$base" worker.adb -o "$name" -bargs -static
    done
)
(
    cd ../../properties
    path="../implementations/ada/$dir"
    python inner_prefix.py --worker prefix "$path/prefix" --worker echo "$path/echo" --out "$path/observed.json"
    if [ "$#" = 1 ]; then
        cp "$path/observed.json" "$1"
    else
        python - "$path/observed.json" <<'PY'
import json
from pathlib import Path
import sys
actual = json.loads(Path(sys.argv[1]).read_text())
expected = json.loads(Path('reports/inner-prefix-control.json').read_text())
for data in (actual, expected):
    del data['revision']
if actual != expected:
    raise SystemExit('Changed inner prefix controls')
PY
    fi
)
