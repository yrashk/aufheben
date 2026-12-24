#!/bin/sh
set -eu
cd "$(dirname "$0")/../implementations/kotlin"
mkdir -p build
dir=$(mktemp -d build/width.XXXXXXXX)
trap 'rm -r "$dir"' EXIT
sed 's/b.bitLength()) > 127/b.bitLength()) >= 127/' Aufheben.kt >"$dir/Dispatch.kt"
sed 's/(word() ushr 32).toByte()/word().toByte()/' Aufheben.kt >"$dir/Byte.kt"
for name in Dispatch Byte; do
    kotlinc "$dir/$name.kt" Worker.kt -cp "$GSON_JAR" -include-runtime -d "$dir/$name.jar"
done
(
    cd ../../properties
    path="../implementations/kotlin/$dir"
    python width_switch.py --worker dispatch "java -cp $path/Dispatch.jar:$GSON_JAR aufheben.WorkerKt" \
        --worker byte "java -cp $path/Byte.jar:$GSON_JAR aufheben.WorkerKt" --out "$path/observed.json"
    if [ "$#" = 1 ]; then
        cp "$path/observed.json" "$1"
    else
        python - "$path/observed.json" <<'PY'
import json
from pathlib import Path
import sys

actual = json.loads(Path(sys.argv[1]).read_text())
expected = json.loads(Path('reports/width-switch-control.json').read_text())
for data in (actual, expected):
    del data['revision']
if actual != expected:
    raise SystemExit('Changed Kotlin boundary controls')
PY
    fi
)
