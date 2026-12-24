#!/bin/sh
# Both workers must tag the projected value and keep the unscaled tape.
set -eu
worker=$1
prefix='{"kind":"affine","lo":4611686018427387904,"hi":4611686018427387904,"scale":2,"offset":0'
program=$prefix',"fail_at":["integer","9223372036854775808"]}'
fixed=$prefix',"fail_at":["integer","9223372036854775809"]}'
blob=AXicY2QAAi4OBjhwAAABRgBU
run=$(printf '{"seed":0,"budget":1,"program":%s}\n' "$program" | "$worker")
echo "$run" | grep -Fq "\"blob\":\"$blob\""
echo "$run" | grep -Fq '"draws":[["integer","9223372036854775808"]]'
for outcome in fail pass; do
    if [ "$outcome" = pass ]; then program=$fixed; fi
    printf '{"op":"replay","program":%s,"blob":"%s"}\n' "$program" "$blob" |
        "$worker" | grep -Fq "\"verdict\":\"$outcome\""
done
