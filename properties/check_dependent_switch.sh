#!/bin/sh
# Break filtering and the collapsed interval independently.
set -eu
cd "$(dirname "$0")/../implementations/kotlin"
mkdir -p build
dir=$(mktemp -d build/dependent.XXXXXXXX)
trap 'rm -r "$dir"' EXIT
sed 's/\&\& x % number("multiple_of")/\&\& draws.first().integerValue() % number("multiple_of")/' Worker.kt >"$dir/Filter.kt"
sed 's/integer(minOf(a, b), maxOf(a, b))/if (a == b) integer(lo, hi) else integer(minOf(a, b), maxOf(a, b))/' Worker.kt >"$dir/Bounds.kt"
for name in Filter Bounds; do
    kotlinc Aufheben.kt "$dir/$name.kt" -cp "$GSON_JAR" -include-runtime -d "$dir/$name.jar"
done
(
    cd ../../properties
    path="../implementations/kotlin/$dir"
    python dependent_switch.py --worker filter "java -cp $path/Filter.jar:$GSON_JAR aufheben.FilterKt" \
        --worker bounds "java -cp $path/Bounds.jar:$GSON_JAR aufheben.BoundsKt" --out "$path/observed.json"
    if [ "$#" = 1 ]; then
        cp "$path/observed.json" "$1"
    else
        python - "$path/observed.json" <<'PY'
import json
from pathlib import Path
import sys

actual = json.loads(Path(sys.argv[1]).read_text())
expected = json.loads(Path('reports/dependent-switch-control.json').read_text())
for data in (actual, expected):
    del data['revision']
if actual != expected:
    raise SystemExit('Changed dependent integer controls')
PY
    fi
)
