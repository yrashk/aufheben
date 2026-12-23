#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p build
for main in balance boxes example samples replay worker tests; do
    file=$main.pas
    if [ -f "examples/$file" ]; then file=examples/$file; fi
    "${FPC:-fpc}" -Fu. -O2 -Sa -FEbuild -FUbuild "$file"
done
