#!/bin/sh
set -eu
# At the first copy attempt, the same four leaves produce a different
# tape depending on the enclosing product. Inspect the final draw.
a='{"kind":"boolean"}'
b='{"kind":"weighted","p":0.5}'
z='{"kind":"weighted","p":0.0}'
pair() { printf '{"kind":"tuple","parts":[%s,%s]}' "$1" "$2"; }
last_draw() {
    printf '{"seed":0,"budget":11,"program":%s}\n' "$1" |
        build/worker | sed 's/.*"draws":\(.*\),"phase".*/\1/'
}
flat=$(printf '{"kind":"tuple","parts":[%s,%s,%s,%s]}' "$a" "$z" "$b" "$z")
grouped=$(pair "$(pair "$a" "$z")" "$(pair "$b" "$z")")
test "$(last_draw "$flat")" = '[[false,false,false,false]]'
test "$(last_draw "$grouped")" = '[[[true,false],[false,false]]]'
