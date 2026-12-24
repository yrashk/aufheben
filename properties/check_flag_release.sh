#!/bin/sh
# Mutate the returned recording and the inclusive upper limit separately.
set -eu
cd "$(dirname "$0")/../implementations/pascal"
dir=$(mktemp -d build/release.XXXXXXXX)
trap 'rm -r "$dir"' EXIT
cp *.pas "$dir/"
(
    cd "$dir"
    sed -i 's/Consumed := EncodeCallback(TC.Tape);/Consumed := Blob;/' hegel.pas
    "${FPC:-fpc}" -B -O2 -Sa -oecho worker.pas
    cp ../../hegel.pas .
    sed -i "s/TupleOrder(Value,P.Elements\['fail_through'\]) > 0/False/" worker.pas
    "${FPC:-fpc}" -B -O2 -Sa -oupper worker.pas
)
(
    cd ../../properties
    path="../implementations/pascal/$dir"
    python flag_release.py --worker echo "$path/echo" --worker upper "$path/upper" --out "$path/observed.json"
    if [ "$#" = 1 ]; then
        cp "$path/observed.json" "$1"
    else
        python - "$path/observed.json" <<'PY'
import json
from pathlib import Path
import sys

actual = json.loads(Path(sys.argv[1]).read_text())
expected = json.loads(Path('reports/flag-release-control.json').read_text())
for data in (actual, expected):
    del data['revision']
if actual != expected:
    raise SystemExit('Changed flag release controls')
PY
    fi
)
