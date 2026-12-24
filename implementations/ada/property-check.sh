#!/bin/sh
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -r "$tmp"' EXIT
sed 's/-(-X) = X/-X = X/' examples/example.adb > "$tmp/example.adb"
sed 's|(Items + 5) / 6|Items / 6|' examples/trays.adb > "$tmp/trays.adb"
base=$(pwd)
(cd "$tmp"
 for main in example trays property_tests; do
    src=$main.adb
    if [ "$main" = property_tests ]; then src=$base/$src; fi
    gnatmake -q -gnat2022 -gnata -I"$base" "$src"
 done)
"$tmp/property_tests"
expect_failure() {
    status=0
    "$@" > "$tmp/out" || status=$?
    test "$status" = 1
}
expect_failure "$tmp/example"
grep -Fx 'Failing input = -1' "$tmp/out"
expect_failure "$tmp/trays"
grep -Fx 'Items 1' "$tmp/out"
blob=$(tail -n 1 "$tmp/out")
test "$blob" = AAEAAAAACgEAAAAB
expect_failure "$tmp/trays" "$blob"
grep -Fx 'Items 1' "$tmp/out"
./build/trays "$blob" | grep -Fx PASSED
expect_failure ./build/trays broken
grep -Fx 'Invalid recording' "$tmp/out"
