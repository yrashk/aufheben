#!/bin/sh
# Compile three isolated copybook variants and reproduce their full reports.
set -eu
cd "$(dirname "$0")/../implementations/cobol"
mkdir -p build
dir=$(mktemp -d build/cdf.XXXXXXXX)
trap 'rm -r "$dir"' EXIT
for kind in uniform inverse truncated; do
    case "$kind" in
        uniform) expr='s/10000000000000 /1000000000000 /' ;;
        inverse) expr='s/10000000000000 /100000000000000 /' ;;
        truncated) expr='s/rounded mode is nearest-even = tail-raw/= tail-raw/' ;;
    esac
    sed "$expr" tail.cpy > "$dir/$kind.cpy"
    sed "s@copy \"tail.cpy\".@copy \"$dir/$kind.cpy\".@" aufheben.cpy > "$dir/$kind-engine.cpy"
    sed "s@copy \"aufheben.cpy\".@copy \"$dir/$kind-engine.cpy\".@" worker.cob > "$dir/$kind.cob"
    "${COBC:-cobc}" -free -x -o "$dir/$kind" "$dir/$kind.cob" -lz
done
(
    cd ../../properties
    path="../implementations/cobol/$dir"
    python cdf_window.py --worker uniform "$path/uniform" --worker inverse "$path/inverse" \
        --worker truncated "$path/truncated" --out "$path/observed.json"
    python - "$path/observed.json" <<'PY'
import json
from pathlib import Path
import sys

actual = json.loads(Path(sys.argv[1]).read_text())
expected = json.loads(Path('reports/cdf-window-control.json').read_text())
for data in (actual, expected):
    del data['revision']
if actual != expected:
    raise SystemExit('Cutoff mutation evidence changed')
PY
)
