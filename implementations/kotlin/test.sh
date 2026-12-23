#!/bin/sh
set -eu
cd "$(dirname "$0")"
mkdir -p build
kotlinc Aufheben.kt examples/Days.kt examples/Delivery.kt examples/Positions.kt Tests.kt -include-runtime -d build/tests.jar
for test in Days Delivery Positions Tests; do
    java -cp build/tests.jar "${test}Kt"
done
