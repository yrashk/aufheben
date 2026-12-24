#!/bin/sh
# The parent and derived value disagree about divisibility on both calls.
set -eu
run='{"program":{"kind":"dependent","lo":-1,"hi":0,"multiple_of":2,"suppress_filter":true},"seed":7,"budget":1}'
printf '%s\n' "$run" | "$1" | grep -Eq '"draws":\[0,-1,-1\],"phase":"generate","verdict":"reject".*"draws":\[-1,0,0\],"phase":"generate","verdict":"pass"'
blob='AXicY2YAAi5GIPEfQkF5DAAQ/wEk'
for threshold in 0 1; do
    verdict=fail
    if [ "$threshold" = 1 ]; then verdict=pass; fi
    answer=$(printf '{"program":{"kind":"dependent","lo":-1,"hi":0,"fail_at":%s},"op":"replay","blob":"%s"}\n' "$threshold" "$blob" | "$1")
    printf '%s\n' "$answer" | grep -Fq "\"blob\":\"$blob\""
    printf '%s\n' "$answer" | grep -Fq "\"draws\":[-1,0,0],\"phase\":\"final\",\"verdict\":\"$verdict\""
done
