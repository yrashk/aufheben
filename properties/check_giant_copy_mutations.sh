#!/bin/sh
# Compile isolated changes to projection width and tuple comparison.
set -eu
cd "$(dirname "$0")/../implementations/cpp"
dir=$(mktemp -d build/copy.XXXXXXXX)
trap 'rm -r "$dir"' EXIT
cp check.cpp "$dir"
for name in truncate prefix; do
    case "$name" in
        truncate) sed 's/return raw\*scale/return Big(raw.get_si())*scale/' worker_codec.h ;;
        prefix) sed 's/return a.size() <=> b.size();/return std::partial_ordering::equivalent;/' worker_codec.h ;;
    esac > "$dir/worker_codec.h"
    if cmp -s worker_codec.h "$dir/worker_codec.h"; then
        echo "Missing mutation site for $name in worker_codec.h" >&2
        exit 1
    fi
    "${CXX:-g++}" -std=c++20 -ffp-contract=off -Iinclude -Ibuild "$dir/check.cpp" \
        -lz -lgmpxx -lgmp -o "$dir/$name"
done
(
    cd ../../properties
    path="../implementations/cpp/$dir"
    python giant_copy.py --worker truncate "$path/truncate" --worker prefix "$path/prefix" --out "$path/observed.json"
    if [ "$#" = 1 ]; then
        cp "$path/observed.json" "$1"
    else
        python - "$path/observed.json" <<'PY'
import json
import sys
from pathlib import Path

actual = json.loads(Path(sys.argv[1]).read_text())
expected = json.loads(Path('reports/giant-copy-control.json').read_text())
for data in (actual, expected):
    del data['revision']
if actual != expected:
    raise SystemExit('Changed giant copy controls')
PY
    fi
)
