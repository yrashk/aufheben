#!/bin/sh
set -eu
cd "$(dirname "$0")/../implementations/pascal"
dir=$(mktemp -d build/residue.XXXXXXXX)
trap 'rm -r "$dir"' EXIT
for name in raw recorded accepted; do
    case "$name" in
        # Only change filtering in the scalar reducer. The verdict still
        # sees the projected value. Other routines have no X or Mask.
        raw) change='/function Evaluate(X: QWord)/,/^  end;/{
                s/Odd(Ord(Value\[Length(Value)\]))/Odd(X xor Mask)/
                s/IsMultiple(Value, Divisor)/IsMultiple(IntToStr(Int64(X xor Mask)), Divisor)/
            }' ;;
        recorded) change='s/Value := Wide(Int64(Final xor Mask))/Value := TWide.Parse(Projected(Final))/' ;;
        accepted) change='s/Bool\[Trials\[J\].Accepted\]/Bool[False]/' ;;
    esac
    sed "$change" worker.pas >"$dir/$name.pas"
    if cmp -s worker.pas "$dir/$name.pas"; then
        echo "mutation did not apply ($name)" >&2
        exit 1
    fi
    "${FPC:-fpc}" -Fu. -O2 -Sa -FE"$dir" -FU"$dir" "$dir/$name.pas"
done
(
    cd ../../properties
    path="../implementations/pascal/$dir"
    python residue_wide.py --worker raw "$path/raw" --worker recorded "$path/recorded" \
        --worker accepted "$path/accepted" --out "$path/observed.json"
    if [ "$#" = 1 ]; then
        cp "$path/observed.json" "$1"
    else
        python - "$path/observed.json" <<'PY'
import json
from pathlib import Path
import sys

actual = json.loads(Path(sys.argv[1]).read_text())
expected = json.loads(Path('reports/residue-wide-control.json').read_text())
for data in (actual, expected):
    del data['revision']
if actual != expected:
    raise SystemExit('wide projection mutation drift')
PY
    fi
)
