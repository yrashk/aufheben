#!/bin/sh
set -eu
# Introduce both manual defects without changing the passing examples.
tmp=$(mktemp -d)
trap 'rm -r "$tmp"' EXIT
sed 's/x + y not = y + x/x - y not = y - x/' examples/example.cob > "$tmp/subtract.cob"
sed 's/giving dollars remainder cents/giving dollars/' examples/change.cob > "$tmp/truncate.cob"
for prog in subtract truncate; do
    "${COBC:-cobc}" -free -x -o "$tmp/$prog" "$tmp/$prog.cob" -lz
done
expect_failure() {
    status=0
    "$@" > "$tmp/result" || status=$?
    test "$status" = 1
}
expect_failure "$tmp/subtract"
grep -Fx 'failed on +0000000000 and -0000000001' "$tmp/result"
expect_failure "$tmp/truncate"
grep -Fx 'failed on +0000000001 cents' "$tmp/result"
blob=$(tail -n 1 "$tmp/result")
test "$blob" = AAEAAAAACgEAAAAB
expect_failure "$tmp/truncate" "$blob"
grep -Fx 'failed on +0000000001 cents' "$tmp/result"
./build/change "$blob" | grep -Fx 'Change not reproduced'
expect_failure ./build/change broken
grep -Fx invalid "$tmp/result"
