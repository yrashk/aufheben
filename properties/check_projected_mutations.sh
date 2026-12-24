#!/bin/sh
set -eu
cd "$(dirname "$0")/../implementations/pascal"
dir=$(mktemp -d "$PWD/build/projected.XXXXXXXX")
trap 'rm -r "$dir"' EXIT
for name in parity divisor suppression; do
    case "$name" in
        parity) change='s/EvenOnly and Odd(Ord(Value/False and Odd(Ord(Value/' ;;
        divisor) change='s/or not IsMultiple(Value, Divisor)/or False/' ;;
        suppression) change='s/and not Suppressed then/then/' ;;
    esac
    sed "$change" worker.pas >"$dir/$name.pas"
    "${FPC:-fpc}" -Fu. -O2 -Sa -FE"$dir" -FU"$dir" "$dir/$name.pas"
done
cd ../../properties
python projected_health.py --worker parity "$dir/parity" --worker divisor "$dir/divisor" \
    --worker suppression "$dir/suppression" --out "$dir/observed.json"
if [ "$#" = 1 ]; then
    cp "$dir/observed.json" "$1"
else
    python - "$dir/observed.json" <<'PY'
import json
from pathlib import Path
import sys

actual = json.loads(Path(sys.argv[1]).read_text())
expected = json.loads(Path('reports/projected-health-control.json').read_text())
for data in (actual, expected):
    del data['revision']
if actual != expected:
    raise SystemExit('projected filter mutation drift')
PY
fi
