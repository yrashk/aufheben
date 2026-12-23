#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p build
for main in balance boxes example samples replay worker tests; do
    "${FPC:-fpc}" -O2 -Sa -FEbuild -FUbuild "$main.pas"
done
