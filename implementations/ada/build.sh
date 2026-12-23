#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p build
for main in worker example trays replay read_meter tests; do
    gnatmake -q -gnat2022 -gnata -O2 -D build "$main.adb" -o "build/$main" -bargs -static
done
