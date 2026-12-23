#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p build
for main in worker example trays replay read_meter tests; do
    file=$main.adb
    if [ -f "examples/$file" ]; then file=examples/$file; fi
    gnatmake -I. -q -gnat2022 -gnata -O2 -D build "$file" -o "build/$main" -bargs -static
done
